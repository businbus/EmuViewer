# EmuViewer

หน้าต่างแยกบน Mac สำหรับดูและกด Android emulator โดยใช้ GPU และไม่ต้องเปิด Android Studio

ที่ต้องมีตัวนี้ เพราะเวลา emulator ใช้ GPU หน้าต่างของมันเองเป็นสีเทาบนเครื่องนี้ แต่ตัว Android วาดภาพได้ปกติ
แอปนี้จึงเปิด emulator แบบซ่อนหน้าต่าง แล้วดึงภาพมาแสดงเอง

## ใช้งาน

- เปิด: `EmuViewer` ใน Applications
- ถ้ามี emulator หลายตัว จะมีรายชื่อให้เลือก ถ้ามีตัวเดียวจะเปิดตัวนั้นเลย
- เพิ่มเครื่องใหม่: สร้างใน Device Manager ของ Android Studio ขนาดจอจะอ่านจากค่าของเครื่องนั้นเอง
- ปิดหน้าต่าง = ปิด emulator ด้วย
- Esc = Back, ล้อเมาส์ = เลื่อน, คีย์บอร์ด Mac พิมพ์ได้เฉพาะอังกฤษและตัวเลข
- ยังไม่รองรับการหมุนจอระหว่างใช้งาน

## แก้โค้ด

ปิดแอปก่อน แล้วรัน `./build.sh` เพื่อสร้างแอปใหม่ทับตัวเดิมใน Applications

| ไฟล์ใน `src/emuviewer` | หน้าที่ |
|---|---|
| `Main` | จุดเริ่ม เลือกเครื่อง และแสดงข้อผิดพลาด |
| `VirtualDevice` | อ่านรายชื่อ emulator และขนาดจอ |
| `EmulatorProcess` | เปิด หา และปิด emulator |
| `EmulatorConnection` | รับภาพ ส่งการแตะและปุ่ม (gRPC) |
| `ScreenFrame` | เก็บภาพล่าสุด |
| `ScreenPanel` | วาดภาพ แปลงเมาส์และคีย์บอร์ด |
| `ViewerWindow` | หน้าต่างและปุ่ม Back / Home / Recent |

## สิ่งที่ต้องมีในเครื่อง

- Android Studio ใน `/Applications` (ใช้ Java ของมัน ไม่ต้องเปิด)
- Android SDK ใน `~/Library/Android/sdk`

ไฟล์ใน `lib` คัดลอกมาจาก Android Studio และ Gradle cache ในเครื่อง ใช้ในเครื่องตัวเองเท่านั้น

Log: `~/Library/Logs/EmuViewer.log` และ `~/Library/Logs/EmuViewer-emulator.log`
