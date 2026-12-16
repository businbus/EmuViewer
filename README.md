# EmuViewer

แอป Mac สำหรับเปิด Android emulator ในหน้าต่างของตัวเอง ภาพวาดด้วย GPU และไม่ต้องเปิด Android Studio ค้างไว้

## ทำไมถึงต้องทำ

เรื่องเริ่มจากงาน Android แบบ kiosk ที่ต้องเช็ก layout บนจอขนาดเท่าตู้จริง emulator ก็น่าจะพอ แต่บนเครื่องที่ใช้อยู่ (MacBook M1 Pro, macOS 15) มันติดแบบนี้

- เปิดด้วย `-gpu host` Android ข้างในวาดภาพปกติ (`adb screencap` ก็ได้ภาพดี) แต่หน้าต่าง emulator เป็นสีเทา
- เปลี่ยนไปใช้ `-gpu swiftshader` เห็นภาพ แต่กระตุก ราว 31ms ต่อเฟรม
- แท็บ Running Devices ใน Android Studio ใช้ได้ แต่ต้องเปิด Studio ทั้งตัวเพื่อดูจอเดียว

Running Devices เห็นภาพเพราะมันดึงเฟรมจาก emulator ผ่าน gRPC แล้ววาดเอง EmuViewer ก็ทำแบบเดียวกัน คือเปิด emulator แบบซ่อนหน้าต่าง รับภาพมาวาดด้วย Metal แล้วส่งเมาส์กับคีย์บอร์ดกลับไป

ส่วนสาเหตุที่หน้าต่างเป็นสีเทายังไม่รู้แน่ชัด ที่ลองแก้แล้วไม่ได้ผลจดไว้ใน [`archive/java/HANDOFF.md`](archive/java/HANDOFF.md) จะได้ไม่ต้องลองซ้ำ

ตัวแรกเขียนด้วย Java Swing (อยู่ใน `archive/java`) ตอนนี้เขียนใหม่เป็น SwiftUI

## ใช้ยังไง

ต้องมี Android SDK อยู่ที่ `~/Library/Android/sdk` จากนั้น build หนึ่งครั้ง

```bash
./build-swift.sh
```

จะได้ `EmuViewer Swift` ใน Applications เปิดแล้วเลือกเครื่องได้เลย เพิ่ม แก้ หรือลบเครื่องก็ทำจากหน้ารายการ

- ปิดหน้าต่างแล้ว emulator ปิดตาม
- Esc คือ Back ล้อเมาส์ใช้เลื่อนจอ
- คีย์บอร์ด Mac พิมพ์ได้เฉพาะอังกฤษ ตัวเลข และเครื่องหมาย
- ยังหมุนจอระหว่างใช้งานไม่ได้

## ของเล่นเสริม: hardware ปลอมทาง USB

ใช้ลองแอป Android ที่คุยกับอุปกรณ์ USB โดยไม่ต้องมีของจริง เปิด emulator ไว้ก่อน แล้วรันจาก Terminal (ยังไม่มีปุ่มในแอป)

ต้องมี NDK และใช้ได้เฉพาะ image ที่ `adb root` ได้ แบบ Google Play ใช้ไม่ได้ ถ้าเปิดหลายเครื่องให้ต่อท้ายด้วยชื่อ เช่น `emulator-5556`

ครั้งแรกหลังบูต Android จะ restart service หนึ่งรอบ แอปที่เปิดอยู่จะโดนปิด และ SELinux ของ emulator จะถูกปิดไว้จนกว่าจะ reboot script จึงรับเฉพาะ `emulator-*` เท่านั้น

emulator มีช่อง USB ช่องเดียว เลยเสียบได้ทีละอย่าง

### Arduino Uno

```bash
tools/fake-arduino/start.sh
```

แอปจะเห็น Uno (`2341:0043`) ผ่าน `UsbManager` กับ `usb-serial-for-android` พิมพ์ใน Terminal แล้วกด Enter คือ Arduino ส่งหาแอป ข้อความจากแอปก็ขึ้นตรงนั้น กด Ctrl+C คือถอดสาย

มันเป็นแค่สาย serial ไม่ได้รัน sketch ให้ ลองแล้วกับ Android 10 และ `usb-serial-for-android` 3.9.0

ถ้ายังไม่มีแอปไว้ทดสอบ รัน `tools/fake-arduino/test-app/run.sh` จะได้แอป `Serial Test`

### เครื่องพิมพ์ใบเสร็จ POS-80

```bash
tools/fake-printer/start.sh
```

แอปจะเห็นเป็นเครื่องพิมพ์ USB (`1fc9:2016`) สั่งพิมพ์อะไรมา ข้อมูล ESC/POS ดิบจะถูกเก็บไว้ที่ `tools/fake-printer/build/jobs/` ข้อมูลเงียบครบ 1 วินาทีถือว่าจบหนึ่งงาน

แอปไว้ทดสอบคือ `tools/fake-printer/test-app/run.sh` จะได้แอป `Print Test` (พิมพ์ได้เฉพาะภาษาอังกฤษ)

อยากให้ออกกระดาษจริงให้เพิ่ม `--printer <ชื่อคิว>` (ดูชื่อคิวด้วย `lpstat -v`) ส่วนนี้ยังไม่ได้ยืนยันกับกระดาษจริง

เครื่องปลอมตอบว่า "พร้อม" ตลอด จึงใช้ทดสอบกรณีกระดาษหมดหรือฝาเปิดไม่ได้ และไม่ตอบคำสั่ง `DLE EOT`

## แก้โค้ด

ใช้ Xcode บน macOS 15 ขึ้นไป

| คำสั่ง | ทำอะไร |
|---|---|
| `./build-swift.sh` | build แล้วติดตั้งทับใน `/Applications` (ปิดแอปก่อน) |
| `swift test` | รัน test |
| `open EmuViewer.xcodeproj` | เปิดใน Xcode แล้วกด Run |
| `./generate-icon.sh` | สร้าง icon ใหม่จาก `Resources/AppIcon.svg` |
| `./generate-grpc.sh` | สร้างโค้ด gRPC ใหม่เมื่อ `.proto` ของ emulator เปลี่ยน (ต้องมี `protoc`) |

โค้ดแอปอยู่ใน `Sources/EmuViewer` ส่วน `Generated` มาจาก `.proto` อย่าแก้มือ แผนงานอยู่ใน [`PLAN.md`](PLAN.md)

เรื่องที่พลาดง่าย

- เวอร์ชัน dependency และข้อความขอใช้กล้องต้องแก้สองที่ให้ตรงกัน คือ `Package.swift` / `build-swift.sh` กับ Xcode project
- `grpc.token` ของ emulator เป็นความลับ ห้าม print ลง log
- จะเช็กว่าจอเทาหรือเปล่าต้องดูหน้าต่างจริง `adb screencap` ได้ภาพปกติเสมอ
- log ของ emulator อยู่ที่ `~/Library/Logs/EmuViewer-emulator.log`

## Credits

Android robot ใน icon ของแอป:

> The Android robot is reproduced or modified from work created and shared by Google and used according to terms described in the [Creative Commons 3.0 Attribution License](https://creativecommons.org/licenses/by/3.0/).

Android is a trademark of Google LLC.
