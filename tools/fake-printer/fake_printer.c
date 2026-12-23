/*
 * A pretend USB receipt printer (POS-80, ESC/POS) that runs inside a rooted Android emulator.
 * It works like ../fake-arduino: the guest kernel's dummy_hcd loops a USB gadget back to its own USB host,
 * so Android apps see a real USB device. Everything the app prints comes out on stdout, unchanged.
 * End of input on stdin unplugs the printer.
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

#define FFS_DIR "/dev/usb-ffs/printer/"
#define GADGET_UDC "/config/usb_gadget/g1/UDC"
#define GET_DEVICE_ID 0x00   /* Printer class requests. */
#define GET_PORT_STATUS 0x01
#define PORT_STATUS_READY 0x18 /* No error, selected, paper present. */
#define DEVICE_ID "MFG:Printer;MDL:POS-80;CMD:ESC/POS;CLS:PRINTER;"

struct speed_descriptors {
    struct usb_interface_descriptor printer;
    struct usb_endpoint_descriptor_no_audio from_host;
    struct usb_endpoint_descriptor_no_audio to_host;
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
        .bLength = sizeof(endpoint), .bDescriptorType = USB_DT_ENDPOINT,
        .bmAttributes = USB_ENDPOINT_XFER_BULK, .wMaxPacketSize = htole16(bulk_packet_size)};
    struct speed_descriptors result;

    result.printer = (struct usb_interface_descriptor) {
        .bLength = sizeof(result.printer), .bDescriptorType = USB_DT_INTERFACE, .bNumEndpoints = 2,
        .bInterfaceClass = USB_CLASS_PRINTER, .bInterfaceSubClass = 1, .bInterfaceProtocol = 2 /* Two-way. */};
    result.from_host = endpoint;
    result.from_host.bEndpointAddress = USB_DIR_OUT | 1;
    result.to_host = endpoint;
    result.to_host.bEndpointAddress = USB_DIR_IN | 2;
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
    descriptors.full_speed_count = htole32(3);
    descriptors.high_speed_count = htole32(3);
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
        fprintf(stderr, "[printer] waiting for the other function\n");
    }
    close(udc);
    return control;
}

/* Answers what an app may ask a printer before printing: its name and whether it is ready. */
static void answer(int control, const struct usb_ctrlrequest *request) {
    unsigned char reply[64] = {0};
    size_t size = 0;
    size_t length = le16toh(request->wLength);

    if (!(request->bRequestType & USB_DIR_IN)) {
        if (read(control, reply, 0) < 0) { /* Reading accepts the request, such as a soft reset. */
            perror("accepting a request");
        }
        return;
    }
    if (request->bRequest == GET_DEVICE_ID) {
        size = 2 + strlen(DEVICE_ID);
        reply[1] = (unsigned char) size; /* Two bytes of length, high byte first. */
        memcpy(reply + 2, DEVICE_ID, strlen(DEVICE_ID));
    } else if (request->bRequest == GET_PORT_STATUS) {
        size = 1;
        reply[0] = PORT_STATUS_READY;
    }
    if (write(control, reply, size < length ? size : length) < 0) {
        perror("answering the app");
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
            fprintf(stderr, "[printer] plugged in\n");
        }
    }
    return NULL;
}

static void *print_from_app(void *argument) {
    int from_host = *(int *) argument;
    static char buffer[16384];
    for (;;) {
        ssize_t received = read(from_host, buffer, sizeof(buffer));
        if (received < 0) {
            usleep(100000); /* Not configured yet, or the app let go of the device. */
            continue;
        }
        if (write(STDOUT_FILENO, buffer, (size_t) received) != received) {
            fail("stdout");
        }
    }
    return NULL;
}

int main(void) {
    int control = plug_in();
    int from_host = open_file(FFS_DIR "ep1", O_RDONLY);
    open_file(FFS_DIR "ep2", O_WRONLY); /* Kept open; this printer never sends anything back. */

    pthread_t control_thread;
    pthread_t output_thread;
    pthread_create(&control_thread, NULL, serve_control, &control);
    pthread_create(&output_thread, NULL, print_from_app, &from_host);

    char ignored[64];
    while (read(STDIN_FILENO, ignored, sizeof(ignored)) > 0) {
    }
    return 0; /* End of input unplugs the device. */
}
