# EmuViewer

หน้าต่างแยกบน Mac สำหรับดูและกด Android emulator โดยใช้ GPU และไม่ต้องเปิด Android Studio

ที่ต้องมีตัวนี้ เพราะเวลา emulator ใช้ GPU หน้าต่างของมันเองเป็นสีเทาบนเครื่องนี้ แต่ตัว Android วาดภาพได้ปกติ
แอปนี้จึงเปิด emulator แบบซ่อนหน้าต่าง แล้วดึงภาพมาแสดงเอง

## ใช้งาน

- เปิด: `EmuViewer Swift` ใน Applications แล้วเลือกเครื่อง
- เพิ่มเครื่องใหม่: สร้างใน Device Manager ของ Android Studio
- ปิดหน้าต่าง = ปิด emulator ด้วย
- Esc = Back, ล้อเมาส์ = เลื่อน, คีย์บอร์ด Mac พิมพ์ได้เฉพาะอังกฤษ ตัวเลข และเครื่องหมาย
- ยังไม่รองรับการหมุนจอระหว่างใช้งาน

## แก้โค้ด

ต้องมี Xcode (macOS 15 ขึ้นไป) และ Android SDK ใน `~/Library/Android/sdk`

| คำสั่ง | ทำอะไร |
|---|---|
| `./build-swift.sh` | build แล้วติดตั้งทับใน `/Applications` (ปิดแอปก่อน) |
| `swift test` | รันเทส |
| `open EmuViewer.xcodeproj` | เปิดใน Xcode แล้วกด Run |
| `./generate-grpc.sh` | สร้างโค้ด gRPC ใหม่ เมื่อ emulator เปลี่ยน `.proto` (ต้องมี `protoc`) |

| โฟลเดอร์ | มีอะไร |
|---|---|
| `Sources/EmuViewer` | โค้ดแอป (`Generated` สร้างจาก `.proto` ห้ามแก้มือ) |
| `Tests/EmuViewerTests` | เทส |
| `Protos` | นิยาม gRPC ของ emulator |
| `archive` | ของเก่าที่เก็บไว้ดู: แอป Java ตัวเดิม และตัวทดลอง Swift |

เวอร์ชันของ dependency และข้อความขอใช้กล้อง ต้องแก้ให้ตรงกันทั้ง `Package.swift` / `build-swift.sh` และโปรเจกต์ Xcode

## ควรรู้

- `grpc.token` ของ emulator เป็นความลับ ห้ามพิมพ์ลง log
- `adb screencap` ได้ภาพปกติแม้หน้าต่างจะเทา ต้องดูหน้าต่างจริง
- Log: `~/Library/Logs/EmuViewer-emulator.log`
- วิธีที่ลองแล้วแก้จอเทาไม่ได้ อยู่ใน `archive/java/HANDOFF.md` ไม่ต้องลองซ้ำ
- แผนงาน: `PLAN.md`
