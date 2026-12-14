# ส่งต่องาน EmuViewer

> **เก็บไว้ดูย้อนหลัง (14 ธ.ค. 2026):** เอกสารนี้พูดถึงแอป Java ตัวเดิม ซึ่งย้ายมาอยู่ใน `archive/java` แล้ว แอปที่พัฒนาต่อคือตัว Swift ที่โฟลเดอร์หลัก

สถานะ ณ 14 ธ.ค. 2026 เขียนไว้ให้เซสชันใหม่ทำต่อได้โดยไม่ต้องรู้บทสนทนาเดิม วิธีใช้แอปและหน้าที่ของแต่ละไฟล์อยู่ใน `README.md`

## คืออะไร

แอป Mac (Java Swing, ราว 700 บรรทัด) ที่เปิด Android emulator ของ Google แบบซ่อนหน้าต่าง แล้วดึงภาพมาแสดงในหน้าต่างของตัวเอง
ได้ทั้งความลื่นของ GPU และหน้าต่างแยก โดยไม่ต้องเปิด Android Studio

- โค้ด: `/Volumes/Shared/Projects/tools/EmuViewer`
- แอปที่ใช้จริง: `/Applications/EmuViewer.app` (มีตัวเดียว `build.sh` สร้างแล้วติดตั้งทับให้)
- Log: `~/Library/Logs/EmuViewer.log`, `~/Library/Logs/EmuViewer-emulator.log`
- เป็น git repo ในเครื่องแล้ว ยังไม่มี remote และ `lib` ไม่อยู่ใน git

จุดเริ่มต้นคืองานแอป Android `letmein_facility_android_kiosk` ที่ต้องเทส layout บนจอขนาดเดียวกับตู้จริง EmuViewer ไม่ได้แตะโค้ดของแอปนั้น

## ทำไมต้องมี

เครื่อง: MacBook M1 Pro, RAM 16GB, macOS 15, จอนอก LG 2560×1440 จอเดียว, emulator 37.3.10

เมื่อ emulator ใช้ GPU (`-gpu host`) Android วาดภาพได้ปกติ แต่หน้าต่างของ emulator เองเป็นสีเทา/ดำ
แผง Running Devices ใน Studio เห็นภาพ เพราะดึงภาพผ่าน gRPC ไปวาดเอง EmuViewer ใช้ทางเดียวกัน

สาเหตุที่แท้จริงยังไม่ได้พิสูจน์ คาดว่าเป็นขั้นตอนที่ emulator เอาภาพขึ้นหน้าต่างผ่าน OpenGL ของ macOS

### ลองแล้วไม่ได้ ไม่ต้องลองซ้ำ

| วิธี | ผล |
|---|---|
| `-gpu swiftshader` | เห็นภาพ แต่กระตุก ราว 31ms ต่อเฟรม |
| ปิด Vulkan หรือใช้ config ขั้นต่ำ | เทา |
| `-feature VulkanNativeSwapchain` | บูตไม่ขึ้น ถ้าปิด `GuestAngle` ด้วยจะบูตได้แต่จอดำ |
| `-gpu angle` | emulator ไม่รับ |
| `-gpu swangle` + `ANGLE_DEFAULT_PLATFORM=metal` | ยังวิ่งบน CPU |
| emulator 35.4.9 | เทาเหมือนเดิม |
| scrcpy กับ emulator | ตัวเข้ารหัสวิดีโอใน image Android 10 ใช้ไม่ได้ |

### ทางที่ผู้ใช้ไม่เอา

- ดึงแผง Running Devices ออกมาเป็นหน้าต่าง
- ฉายจอเครื่องจริงแทน emulator
- Genymotion (ลื่น แต่ลายน้ำใหญ่)

## ทำงานอย่างไร

1. `VirtualDevice` อ่าน `~/.android/avd/*.ini` และ `config.ini` เพื่อเอาชื่อกับขนาดจอ ถ้ามีเครื่องเดียวเปิดเลย ถ้ามีหลายเครื่องแสดงรายการ
2. `EmulatorProcess` สั่ง `emulator -avd X -gpu host -qt-hide-window -no-snapshot -grpc <พอร์ตว่าง> -grpc-use-token`
3. อ่านพอร์ตกับ token จาก `~/Library/Caches/TemporaryItems/avd/running/pid_<PID>.ini` (token เป็นความลับ อย่าพิมพ์ลง log)
4. `EmulatorConnection` เรียก `streamScreenshot` แบบ `MMAP` + `RGBA8888` emulator เขียนภาพลงไฟล์ร่วม แล้วส่งข้อความบอกว่ามีเฟรมใหม่
5. เมาส์และคีย์บอร์ดส่งกลับผ่าน `streamInputEvent`
6. ปิดหน้าต่างหรือ ⌘Q จะสั่ง `adb emu kill`

นิยามของ gRPC อยู่ที่ `~/Library/Android/sdk/emulator/lib/emulator_controller.proto`

### เรื่องที่ตั้งใจทำไว้ อย่าแก้โดยไม่รู้เหตุผล

- **`-Dsun.java2d.metal=true`**: บังคับให้ Java วาดผ่าน Metal เลี่ยง OpenGL ที่สงสัยว่าเป็นตัวปัญหา
- **ล้อเมาส์ส่งเป็นการลากนิ้ว**: emulator ทิ้ง wheel event บนเครื่องจอสัมผัส
- **`-no-snapshot`**: ลอง `-snapshot viewer` แล้ว emulator ไม่ยอมบันทึก บูตใหม่ใช้แค่ราว 8 วินาที
- **`QuitStrategy.CLOSE_ALL_WINDOWS`**: ถ้าเอาออก ⌘Q จะทิ้ง emulator ค้างไว้เบื้องหลัง
- **`System.exit(0)` ตอนกด Cancel**: ใช้ `return` แล้วแอปค้าง
- **`hw.gpu.mode = swiftshader` ใน config ของ AVD**: ให้ปุ่ม ▶ ใน Studio ยังเห็นภาพ EmuViewer ใช้ `-gpu host` ทับเองอยู่แล้ว

### ไลบรารี

ไฟล์ใน `lib` คัดลอกจาก Android Studio และ Gradle cache ในเครื่อง ยังไม่ได้เช็กสิทธิ์แจกต่อ **อย่าเอาขึ้น repo สาธารณะ**
ถ้าจะแจก ควรสร้าง stub จาก `.proto` เองและใช้ grpc-java ปกติ แอปใช้ Java (JBR 25) ใน Android Studio จึงต้องมี Studio ติดตั้งอยู่

## ผลทดสอบ

- ดึงภาพ 1200×1920 ได้ 60fps หน่วงราว 4ms
- เลื่อนหน้า Settings 347 เฟรม ไม่มีเฟรมกระตุก (p50 5ms, p90 6ms)
- AGS6: แตะ ลาก เลื่อน พิมพ์ ปุ่ม Home เลือกจากรายการ ปิดด้วยปุ่มแดง และ Quit จากเมนู ใช้ได้
- จอ 800×1280: ภาพขึ้นและปัดได้ ทดสอบผ่านคลาสของแอปโดยตรง ไม่ได้ผ่านหน้าเลือกเครื่อง

### ยังไม่ได้ทดสอบ

- กด Cancel ซ้ำหลังแก้บั๊ก
- ปุ่ม Back และ Recent
- กด Run จาก Android Studio ลง emulator ที่ EmuViewer เปิดไว้ (ควรเห็นเป็น `emulator-5554`)
- ครั้งหนึ่งพิมพ์ `20060` แล้วได้ `_2006033` และอีกครั้งหนึ่ง Backspace ไม่ลบ ลองซ้ำหลายรอบไม่เกิดอีก
  อาจเป็นเพราะผู้ใช้กดพร้อมกัน แต่ยังไม่ยืนยัน

## ข้อจำกัดและจุดที่รู้ว่ายังไม่ดี

- หมุนจอระหว่างใช้งานไม่ได้
- คีย์บอร์ด Mac พิมพ์ได้เฉพาะ ASCII ภาษาไทยต้องใช้คีย์บอร์ดบนจอ
- ถ้าแอปถูก force quit หรือจบด้วยข้อผิดพลาด emulator อาจค้างอยู่เบื้องหลัง
  เปิดแอปใหม่จะต่อกับตัวเดิมได้ แต่ปิดแล้วจะไม่ปิด emulator ให้ เพราะถือว่าไม่ได้เปิดเอง (`startedHere = false`)
  ปิดเองได้ด้วย `~/Library/Android/sdk/platform-tools/adb -s emulator-5554 emu kill`
- ยังไม่มีไอคอนแอป
- หน้าเลือกเครื่องไม่ขึ้นถ้ามี AVD ตัวเดียว

## งานถัดไปที่คุยค้างไว้

1. ผู้ใช้ถามว่าทำไมเปิดแล้วไม่มีรายการให้เลือก คำตอบคือมี AVD ตัวเดียว
2. เสนอสร้าง AVD เพิ่มจาก Android 10 ที่มีอยู่แล้ว **ผู้ใช้ยังไม่ได้ตอบตกลง**

| เครื่อง | ขนาดจอ | dpi |
|---|---|---|
| rk3568 | 800×1280 | 160 |
| Hikvision | 1080×1920 | 180 |
| Huawei AGS6 (มีแล้ว `AGS6_API_29`) | 1200×1920 | 280 |

สร้างได้โดยคัดลอก `config.ini` ของ AGS6 แล้วแก้ขนาดจอ dpi ชื่อ และ skin พร้อมทำไฟล์ `.ini` ที่ชี้ไปโฟลเดอร์นั้น

`~/Library/Android/emulator-35.4.9` (ราว 1GB) ไม่ได้ใช้แล้ว บอกผู้ใช้แล้วว่าลบได้

## เทคนิคตอนทดสอบ

- **อย่าเชื่อ `adb screencap`** มันได้ภาพปกติแม้หน้าต่างจะเทา ต้องดูหน้าต่างจริง
- Computer use เห็นแอปนี้เป็น `net.java.openjdk.java` ถ่ายภาพและกดปุ่ม Back/Home/Recent ได้ แต่แตะในจอ Android จากเบื้องหลังไม่ได้
- ทดสอบการแตะโดยเขียนคลาสใน package `emuviewer` ส่ง `MouseEvent` เข้า `ScreenPanel`
  ส่วน `KeyEvent` ต้องเรียก `KeyListener` ตรง ๆ เพราะ Swing ทิ้งคีย์ของหน้าต่างที่ไม่ได้โฟกัส
- ใช้ `adb -s emulator-5554` เสมอ บางครั้งมีแท็บเล็ตจริงต่ออยู่ด้วย
- `ls` ในเครื่องนี้คือ eza และเคยค้างใน `/Volumes/Shared` ใช้ `/bin/ls` แทน

## วิธีทำงานกับผู้ใช้

- ตอบเป็นภาษาไทย สั้นและตรง
- อย่าให้นั่งรอลองทีละอย่าง บอกเกณฑ์ว่าจะหยุดเมื่อไร และดูผลด้วยตาก่อนบอกว่าเสร็จ
- อย่า commit หรือ push ถ้าไม่ได้สั่ง
- ปิดแอปก่อนรัน `build.sh` และบอกก่อนถ้าจะปิดหน้าต่างที่ผู้ใช้เปิดอยู่
