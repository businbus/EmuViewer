/*
 * A pretend Arduino Uno (USB 2341:0043, CDC ACM serial) that runs inside a rooted Android emulator.
 * The guest kernel's dummy_hcd loops a USB gadget back to its own USB host, so Android apps see a real USB
 * device. What the app sends comes out on stdout, and stdin is sent to the app.
 */
#include <endian.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/usb/ch9.h>
#include <linux/usb/functionfs.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define FFS_DIR "/dev/usb-ffs/arduino/"
#define GADGET_UDC "/config/usb_gadget/g1/UDC"
#define SET_LINE_CODING 0x20
#define GET_LINE_CODING 0x21

struct speed_descriptors {
    struct usb_interface_descriptor control;
    struct usb_endpoint_descriptor_no_audio notify;
    struct usb_interface_descriptor data;
    struct usb_endpoint_descriptor_no_audio to_host;
    struct usb_endpoint_descriptor_no_audio from_host;
} __attribute__((packed));

struct all_descriptors {
    struct usb_functionfs_descs_head_v2 head;
    __le32 full_speed_count;
    __le32 high_speed_count;
    struct speed_descriptors full_speed;
    struct speed_descriptors high_speed;
} __attribute__((packed));

static struct speed_descriptors describe(int bulk_packet_size) {
    struct usb_endpoint_descriptor_no_audio endpoint = {
        .bLength = sizeof(endpoint), .bDescriptorType = USB_DT_ENDPOINT};
    struct usb_interface_descriptor interface = {
        .bLength = sizeof(interface), .bDescriptorType = USB_DT_INTERFACE};
    struct speed_descriptors result;

    result.control = interface;
    result.control.bInterfaceNumber = 0;
    result.control.bNumEndpoints = 1;
    result.control.bInterfaceClass = USB_CLASS_COMM;
    result.control.bInterfaceSubClass = 2; /* Abstract control model: a serial port. */
    result.control.bInterfaceProtocol = 1;

    result.notify = endpoint;
    result.notify.bEndpointAddress = USB_DIR_IN | 1;
    result.notify.bmAttributes = USB_ENDPOINT_XFER_INT;
    result.notify.wMaxPacketSize = htole16(8);
    result.notify.bInterval = 10;

    result.data = interface;
    result.data.bInterfaceNumber = 1;
    result.data.bNumEndpoints = 2;
    result.data.bInterfaceClass = USB_CLASS_CDC_DATA;

    result.to_host = endpoint;
    result.to_host.bEndpointAddress = USB_DIR_IN | 2;
    result.to_host.bmAttributes = USB_ENDPOINT_XFER_BULK;
    result.to_host.wMaxPacketSize = htole16(bulk_packet_size);

    result.from_host = endpoint;
    result.from_host.bEndpointAddress = USB_DIR_OUT | 3;
    result.from_host.bmAttributes = USB_ENDPOINT_XFER_BULK;
    result.from_host.wMaxPacketSize = htole16(bulk_packet_size);
    return result;
}

static void fail(const char *what) {
    perror(what);
    exit(1);
}

static int open_file(const char *path, int flags) {
    int file = open(path, flags);
    if (file < 0) {
        fail(path);
    }
    return file;
}

/* Tells the kernel what the device looks like, then plugs it in. */
static int plug_in(void) {
    static struct all_descriptors descriptors;
    static const struct usb_functionfs_strings_head strings = {
        .magic = FUNCTIONFS_STRINGS_MAGIC, .length = sizeof(strings)};

    descriptors.head.magic = htole32(FUNCTIONFS_DESCRIPTORS_MAGIC_V2);
    descriptors.head.length = htole32(sizeof(descriptors));
    descriptors.head.flags = htole32(FUNCTIONFS_HAS_FS_DESC | FUNCTIONFS_HAS_HS_DESC);
    descriptors.full_speed_count = htole32(5);
    descriptors.high_speed_count = htole32(5);
    descriptors.full_speed = describe(64);
    descriptors.high_speed = describe(512);

    int control = open_file(FFS_DIR "ep0", O_RDWR);
    if (write(control, &descriptors, sizeof(descriptors)) < 0) {
        fail("descriptors");
    }
    if (write(control, &strings, sizeof(strings)) < 0) {
        fail("strings");
    }
    int udc = open_file(GADGET_UDC, O_WRONLY);
    if (write(udc, "dummy_udc.0", strlen("dummy_udc.0")) < 0) {
        /* A device with two functions plugs in only once both programs have described theirs. */
        if (errno != ENODEV) {
            fail("plugging in");
        }
        fprintf(stderr, "[arduino] waiting for the other function\n");
    }
    close(udc);
    return control;
}

/* Answers the serial port settings an app sends, such as the baud rate. */
static void answer(int control, const struct usb_ctrlrequest *request) {
    static unsigned char line_coding[7] = {0x80, 0x25, 0, 0, 0, 0, 8}; /* 9600 8N1 */
    unsigned char buffer[64];
    size_t length = le16toh(request->wLength);
    if (length > sizeof(buffer)) {
        length = sizeof(buffer);
    }
    if (request->bRequestType & USB_DIR_IN) {
        size_t size = request->bRequest == GET_LINE_CODING ? sizeof(line_coding) : 0;
        if (write(control, line_coding, size < length ? size : length) < 0) {
            perror("answering the app");
        }
        return;
    }
    ssize_t received = read(control, buffer, length); /* Reading also accepts the request. */
    if (received < 0) {
        perror("reading from the app");
        return;
    }
    if (request->bRequest == SET_LINE_CODING && received == sizeof(line_coding)) {
        memcpy(line_coding, buffer, sizeof(line_coding));
        unsigned baud = buffer[0] | buffer[1] << 8 | buffer[2] << 16 | (unsigned) buffer[3] << 24;
        fprintf(stderr, "[arduino] the app set %u baud\n", baud);
    }
}

static void *serve_control(void *argument) {
    int control = *(int *) argument;
    struct usb_functionfs_event event;
    while (read(control, &event, sizeof(event)) == sizeof(event)) {
        if (event.type == FUNCTIONFS_SETUP) {
            answer(control, &event.u.setup);
        }
        if (event.type == FUNCTIONFS_ENABLE) {
            fprintf(stderr, "[arduino] plugged in\n");
        }
    }
    return NULL;
}

static void *print_from_app(void *argument) {
    int from_host = *(int *) argument;
    char buffer[512];
    for (;;) {
        ssize_t received = read(from_host, buffer, sizeof(buffer));
        if (received < 0) {
            usleep(100000); /* Not configured yet, or the app let go of the device. */
            continue;
        }
        if (write(STDOUT_FILENO, buffer, (size_t) received) < 0) {
            fail("stdout");
        }
    }
    return NULL;
}

int main(void) {
    int control = plug_in();
    open_file(FFS_DIR "ep1", O_RDWR); /* Kept open; a plain serial port never sends notifications. */
    int to_host = open_file(FFS_DIR "ep2", O_WRONLY);
    int from_host = open_file(FFS_DIR "ep3", O_RDONLY);

    pthread_t control_thread;
    pthread_t output_thread;
    pthread_create(&control_thread, NULL, serve_control, &control);
    pthread_create(&output_thread, NULL, print_from_app, &from_host);

    char buffer[512];
    ssize_t typed;
    while ((typed = read(STDIN_FILENO, buffer, sizeof(buffer))) > 0) {
        if (write(to_host, buffer, (size_t) typed) < 0) {
            perror("[arduino] not sent, no app has the port open");
        }
    }
    return 0; /* End of input unplugs the device. */
}
