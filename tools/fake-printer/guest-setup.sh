#!/system/bin/sh
# Runs as root inside the emulator. Everything it changes is forgotten when the emulator restarts.
set -e
setenforce 0

# Android only looks for USB devices if the hardware says it can be a USB host.
if ! pm list features | grep -q android.hardware.usb.host; then
    PERMISSIONS=/data/local/tmp/permissions
    if grep -q " /vendor/etc/permissions " /proc/mounts; then umount /vendor/etc/permissions; fi
    rm -rf $PERMISSIONS
    cp -r /vendor/etc/permissions $PERMISSIONS
    echo '<permissions><feature name="android.hardware.usb.host"/></permissions>' > $PERMISSIONS/android.hardware.usb.host.xml
    chmod 755 $PERMISSIONS
    chmod 644 $PERMISSIONS/*
    # An empty copy would take the camera and other features away from Android.
    for file in $PERMISSIONS/*.xml; do [ -s $file ] || { echo "Empty copy: $file"; exit 1; }; done
    mount --bind $PERMISSIONS /vendor/etc/permissions
    setprop sys.boot_completed 0
    stop
    start
fi

# The emulator has one USB port, held by Android's own gadget, and Android allows no second gadget.
# So that gadget is turned into the printer. adb does not use it.
GADGET=/config/usb_gadget/g1
if [ -n "$(cat $GADGET/UDC)" ]; then echo "" > $GADGET/UDC; fi
for link in $GADGET/configs/b.1/*; do
    if [ -L $link ]; then rm $link; fi
done
mkdir -p $GADGET/strings/0x409 $GADGET/functions/ffs.printer /dev/usb-ffs/printer
echo 0x1fc9 > $GADGET/idVendor # The same IDs as the real POS-80.
echo 0x2016 > $GADGET/idProduct
echo "printer" > $GADGET/strings/0x409/manufacturer
echo "POS-80" > $GADGET/strings/0x409/product
echo "FAKE0002" > $GADGET/strings/0x409/serialnumber
ln -s $GADGET/functions/ffs.printer $GADGET/configs/b.1/f1
grep -q /dev/usb-ffs/printer /proc/mounts || mount -t functionfs printer /dev/usb-ffs/printer
