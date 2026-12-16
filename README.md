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

เปิดแอปแล้วเลือกเครื่องได้เลย เพิ่ม แก้ หรือลบเครื่องก็ทำจากหน้ารายการ ต้องมี Android SDK ติดตั้งไว้ในเครื่อง

- ปิดหน้าต่างแล้ว emulator ปิดตาม
- Esc คือ Back ล้อเมาส์ใช้เลื่อนจอ
- คีย์บอร์ด Mac พิมพ์ได้เฉพาะอังกฤษ ตัวเลข และเครื่องหมาย
- ยังหมุนจอระหว่างใช้งานไม่ได้

## Credits

Android robot ใน icon ของแอป:

> The Android robot is reproduced or modified from work created and shared by Google and used according to terms described in the [Creative Commons 3.0 Attribution License](https://creativecommons.org/licenses/by/3.0/).

Android is a trademark of Google LLC.
