# EmuViewer

แอป Mac สำหรับเปิด Android emulator ในหน้าต่างของตัวเอง ภาพลื่นเพราะใช้ GPU และไม่ต้องเปิด Android Studio

## ทำไมถึงต้องทำ

- ให้ emulator ใช้ GPU แล้วหน้าต่างของมันเป็นสีเทา ทั้งที่ Android ข้างในทำงานปกติ
- ให้วาดด้วย CPU แทน เห็นภาพแต่กระตุก
- ดูผ่านแท็บ Running Devices ใน Android Studio ได้ แต่ต้องเปิด Studio ทั้งตัวเพื่อดูจอเดียว

EmuViewer จึงเปิด emulator แบบซ่อนหน้าต่าง แล้วดึงภาพมาแสดงเอง ได้ทั้งความลื่นของ GPU และหน้าต่างแยกโดยไม่ต้องเปิด Studio

## ทำอะไรได้

**เปิดและใช้เครื่อง**
- เห็นรายการ emulator ในเครื่อง พร้อมขนาดจอ, dpi, RAM และสถานะเปิดหรือปิด
- คลิกและลากเหมือนแตะจอ ล้อเมาส์ใช้เลื่อน พิมพ์จากคีย์บอร์ด Mac ได้
- ปุ่ม Back, Home, Recent และกด Esc แทน Back
- ดู fps ของภาพได้ที่มุมล่าง

**จัดการเครื่อง**
- เพิ่ม แก้ไข และลบ emulator ได้ในแอป
- ตั้งขนาดจอ, dpi, refresh rate, RAM, CPU และพื้นที่เก็บข้อมูล โดยบอกด้วยว่า layout จะเห็นเป็นกี่ dp
- เลือกกล้องหน้าและกล้องหลังของแต่ละเครื่อง จะใช้กล้องของ Mac หรือภาพจำลองก็ได้

## ต้องมีอะไรก่อน

- macOS 15 ขึ้นไป
- Android SDK ที่ `~/Library/Android/sdk` พร้อม emulator
- Android system image อย่างน้อยหนึ่งเวอร์ชัน ตอนนี้ยังต้องติดตั้งผ่าน Android Studio

## Credits

Android robot ใน icon ของแอป:

> The Android robot is reproduced or modified from work created and shared by Google and used according to terms described in the [Creative Commons 3.0 Attribution License](https://creativecommons.org/licenses/by/3.0/).

Android is a trademark of Google LLC.
