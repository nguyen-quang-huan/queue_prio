# Custom FPGA/SoC IP `queue_prio_ip` — Hàng Đợi Ưu Tiên 8 Mục (Min-Priority Queue)

![FPGA](https://img.shields.io/badge/FPGA-Xilinx%20Artix--7%20XC7A35T-blue)
![Board](https://img.shields.io/badge/Board-Digilent%20Arty%20A7--35T-green)
![Toolchain](https://img.shields.io/badge/Toolchain-Vivado%20%26%20Vitis%202022.2-orange)
![Interface](https://img.shields.io/badge/Bus-AMBA%20AXI4--Lite%20(128B)-purple)
![XSim](https://img.shields.io/badge/XSim%20Tests-8%2C247%2F8%2C247%20PASS-brightgreen)
![AXI VIP](https://img.shields.io/badge/AXI%20VIP-286%2F286%20PASS%20(0%20Violations)-brightgreen)
![Timing](https://img.shields.io/badge/Timing%20%40100MHz-WNS%20%2B0.657ns-success)
[![Demo Video](https://img.shields.io/badge/YouTube-Video%20Ch%E1%BA%A1y%20Th%E1%BB%B1c%20T%E1%BA%BF-red?logo=youtube)](https://youtu.be/kNCl5246Pxs?si=FU6NXh_StkqWOyBO)

Dự án thiết kế hoàn chỉnh từ mức **RTL Verilog-2001** đến **hệ thống SoC MicroBlaze & ứng dụng Vitis** cho lõi IP phần cứng **`queue_prio_ip`** (`user.org:user:queue_prio_ip:1.0`) — **Hàng đợi ưu tiên 8 mục lấy phần tử nhỏ nhất (8-Entry Min-Priority Queue)** trên kit **Digilent Arty A7-35T**.

- **Học phần:** Thiết kế hệ thống nhúng *(Nhóm đề tài: Bộ nhớ và Cấu trúc dữ liệu)*
- **Sinh viên thực hiện:** Nguyễn Quang Huân (`DT070220`) — Khoa Điện tử Vi mạch, Học viện Kỹ thuật Mật mã
- **Phần cứng mục tiêu:** Digilent Arty A7-35T (`xc7a35ticsg324-1L`, board part `digilentinc.com:arty-a7-35:part0:1.1`)
- **Công cụ phát triển:** Xilinx Vivado 2022.2 & Vitis 2022.2

---

## Mục lục

1. [Tổng quan kiến trúc `queue_prio_ip`](#1-tổng-quan-kiến-trúc-queue_prio_ip)
2. [Bản đồ thanh ghi AXI4-Lite (128-Byte)](#2-bản-đồ-thanh-ghi-axi4-lite-128-byte)
3. [Kiến trúc hệ thống SoC MicroBlaze & Ràng buộc chân Arty A7-35T](#3-kiến-trúc-hệ-thống-soc-microblaze--ràng-buộc-chân-arty-a7-35t)
4. [Kết quả kiểm chứng (XSim, AXI VIP, Tài nguyên, Định thời, Công suất)](#4-kết-quả-kiểm-chứng)
5. [Video chạy thực tế trên Kit Digilent Arty A7-35T](#5-video-chạy-thực-tế-trên-kit-digilent-arty-a7-35t)
6. [Trình điều khiển C (Vitis BSP Driver API)](#6-trình-điều-khiển-c-vitis-bsp-driver-api)
7. [Hướng dẫn chạy mô phỏng, nạp kit & tái tạo dự án](#7-hướng-dẫn-chạy-mô-phỏng-nạp-kit--tái-tạo-dự-án)
8. [Cấu trúc thư mục kho lưu trữ](#8-cấu-trúc-thư-mục-kho-lưu-trữ)

---

## 1. Tổng quan kiến trúc `queue_prio_ip`

Khối IP được tổ chức phân cấp 3 module (`queue_prio_ip.v` → `queue_prio_ip_S00_AXI.v` → `queue_prio_core.v`) theo kiến trúc **Mảng thanh ghi dịch sắp xếp song song (Parallel Sorted Shift-Register Array)** với 8 ô nhớ `slot[0..7]` luôn bảo toàn thứ tự tăng dần (`slot[0]` luôn là phần tử nhỏ nhất):

- **Độ trễ tất định O(1) @ 100 MHz (`10 ns`):** Thực thi `PUSH`, `POP_MIN`, thao tác nguyên tử đồng thời `PUSH+POP` (`CTRL = 0x03`) và `CLEAR` trong đúng **1 chu kỳ xung nhịp**; thao tác `PEEK_MIN` tức thời (**0 chu kỳ**, đọc tổ hợp trực tiếp `slot[0]`).
- **Ổn định FIFO khi trùng khóa (FIFO Tie-Breaking):** 8 bộ so sánh song song dùng điều kiện `<=` đảm bảo các phần tử có cùng `KEY` luôn trích xuất đúng thứ tự vào trước ra trước.
- **So sánh Có dấu / Không dấu 32-bit bằng 1 cổng XOR:** Ánh xạ `k_cmp = {k[31] ^ cfg_signed_mode, k[30:0]}` giúp dùng chung một bộ so sánh không dấu duy nhất cho cả `uint32_t` và `int32_t` bù 2.
- **Chế độ Bounded Top-8 (`DROP_MAX_ON_FULL`) & Ghi tắt 1 lệnh (`PUSH_AUTO_KEY`):** Hỗ trợ tự động loại bỏ `slot[7]` khi đầy nếu khóa mới nhỏ hơn, và mạch *combinational bypass forwarding* cho `PUSH_AUTO_KEY` (`0x14`) giúp giảm một nửa số giao dịch AXI.
- **Giao diện AXI4-Lite an toàn áp lực nghẽn (*Back-pressure Safe*):** Hỗ trợ mặt nạ `WSTRB[3:0]`, chặn ghi đè kênh đọc bằng điều kiện `~axi_rvalid`, đọc `PEEK`/`POP`/`DBG` hoàn toàn không gây hiệu ứng phụ (*side-effect-free*).

| Sơ đồ mức RTL (Elaborated Design) | Đóng gói IP-XACT (`Ports & Interfaces`) |
| :---: | :---: |
| ![RTL Elaborated Design](docs/images/rtl_elaborated.png) | ![IP Packager](docs/images/package_ip.png) |

---

## 2. Bản đồ thanh ghi AXI4-Lite (128-Byte)

Địa chỉ nền trên SoC MicroBlaze: **`Base Address = 0x44A0_0000`** (`C_S00_AXI_ADDR_WIDTH = 7`, không gian 32 thanh ghi 32-bit).

| Offset | Tên thanh ghi | Quyền | Mô tả chi tiết các trường bit |
| :---: | :--- | :---: | :--- |
| `0x00` | `CTRL` | W | Xung lệnh 1 chu kỳ: `[0]=PUSH`, `[1]=POP`, `[2]=CLEAR`, `[3]=CLR_ERR` |
| `0x04` | `STATUS` | R | `[0]=EMPTY`, `[1]=FULL`, `[2]=ERR_OVF`, `[3]=ERR_UDF`, `[4]=POP_VALID`, `[11:8]=COUNT`, `[19:16]=CAPACITY(8)`, `[31:24]=VALID_MASK[7:0]` |
| `0x08` | `CFG` | R/W | `[0]=SIGNED_MODE` (`0`: không dấu, `1`: có dấu bù 2); `[1]=DROP_MAX_ON_FULL` |
| `0x0C` | `DIN_KEY` | R/W | Khóa ưu tiên đầu vào 32-bit (hỗ trợ ghi từng byte theo `WSTRB`) |
| `0x10` | `DIN_DATA` | R/W | Payload dữ liệu đầu vào 32-bit (mặc định `0`) |
| `0x14` | `PUSH_AUTO_KEY` | W | Ghi tắt 1 bước: chuyển tiếp trực tiếp khóa sang lõi & phát xung `PUSH` ngay trong 1 chu kỳ |
| `0x18` | `PEEK_KEY` | R | Xem khóa nhỏ nhất `slot[0].key` (0 chu kỳ, không làm đổi hàng đợi) |
| `0x1C` | `PEEK_DATA` | R | Xem payload nhỏ nhất `slot[0].data` |
| `0x20` | `POP_KEY` | R | Khóa của phần tử nhỏ nhất đã chốt sau lệnh `POP` gần nhất |
| `0x24` | `POP_DATA` | R | Payload của phần tử nhỏ nhất đã chốt sau lệnh `POP` gần nhất |
| `0x28` | `IP_ID` | R | Mã nhận diện phần cứng hằng số `0x51500108` (`"QP"`, v1.0, 8 mục) |
| `0x2C..0x3C` | `RESERVED` | R | Vùng địa chỉ dự phòng mở rộng (đọc trả về `0x00000000`) |
| `0x40..0x5C` | `DBG_KEY[0..7]` | R | Cửa sổ debug đọc trực tiếp khóa của 8 ô nhớ phần cứng `slot[0..7]` |
| `0x60..0x7C` | `DBG_DATA[0..7]` | R | Cửa sổ debug đọc trực tiếp payload của 8 ô nhớ phần cứng `slot[0..7]` |

---

## 3. Kiến trúc hệ thống SoC MicroBlaze & Ràng buộc chân Arty A7-35T

| Block Design (`design_1.bd`) | Bản đồ địa chỉ (`Address Editor`) |
| :---: | :---: |
| ![Vivado Block Design](docs/images/vivado_bd.png) | ![Vivado Address Editor](docs/images/address_editor.png) |

### Bản đồ địa chỉ hệ thống MicroBlaze (100 MHz, 1 miền clock duy nhất)
| Ngoại vi / Bộ nhớ | Base Address | High Address | Kích thước | Chức năng |
| :--- | :---: | :---: | :---: | :--- |
| `microblaze_0_local_memory` | `0x0000_0000` | `0x0000_FFFF` | 64 KB | LMB BRAM lệnh & dữ liệu (`16 × RAMB36E1`) |
| `axi_gpio_0` | `0x4000_0000` | `0x4000_FFFF` | 64 KB | Kênh 1: `SW3..SW0`, Kênh 2: `BTN3..BTN0` |
| `axi_uartlite_0` | `0x4060_0000` | `0x4060_FFFF` | 64 KB | USB-UART Console (`115200 bps, 8N1`) |
| **`queue_prio_ip_0`** | **`0x44A0_0000`** | **`0x44A0_FFFF`** | **64 KB** | **Custom IP 8-Entry Min-Priority Queue** |

### Ánh xạ chân LED phần cứng (`constraints/arty_a7_35t_queue.xdc`)
| Tín hiệu RTL | Chân FPGA (Arty A7-35T) | Chuẩn I/O | Ý nghĩa hiển thị trực tiếp bằng phần cứng |
| :--- | :---: | :---: | :--- |
| `led_count[3:0]` | `T10, T9, J5, H5` (`LD7..LD4`) | `LVCMOS33` | Hiển thị nhị phân số mục hiện có (`0000`..`1000` = `0..8`) |
| `led_status_rgb[0]` | `E1` (`LD0_B`) | `LVCMOS33` | **Xanh dương:** Hàng đợi rỗng (`EMPTY`, không lỗi) |
| `led_status_rgb[1]` | `F6` (`LD0_G`) | `LVCMOS33` | **Xanh lá:** Đang hoạt động (`1..7` mục, không lỗi) |
| `led_status_rgb[2]` | `G6` (`LD0_R`) | `LVCMOS33` | **Đỏ:** Hàng đợi đầy (`FULL 8/8`) hoặc có cờ `ERR_OVF`/`ERR_UDF` |
| `CFGBVS` / `CONFIG_VOLTAGE` | Bank 0 (`VCCO`, `3.3V`) | — | Loại bỏ hoàn toàn cảnh báo DRC `CFGBVS-1` |

---

## 4. Kết quả kiểm chứng

### Tổng hợp chỉ tiêu đã xác nhận (Vivado 2022.2 & Vitis 2022.2)

| Hạng mục kiểm chứng | Kết quả thực tế | Tệp minh chứng |
| :--- | :--- | :--- |
| **Mô phỏng Vivado XSim (BFM + Golden Model)** | **8.247 / 8.247 PASS (0 lỗi)**, kết thúc tại `225.245 ns` (8 kịch bản + 200 lệnh ngẫu nhiên) | `sim/tb_queue_prio_ip.sv` |
| **Kiểm chứng giao thức Xilinx AXI VIP** | **286 / 286 PASS (0 lỗi, 0 vi phạm `AXI4PC`)** với `axi_vip v1.1` Master AXI4-Lite | `queue_prio_ip_tb/` |
| **Đóng gói chuẩn IP-XACT** | `ipx::check_integrity`: **PASS (0 lỗi, 0 cảnh báo)** | `queue_prio_ip/ip_repo/queue_prio_ip_1_0/component.xml` |
| **Tài nguyên riêng `queue_prio_ip_0`** | **1.178 LUT (5,66%)**, **708 FF (1,70%)** *(core: 1.128 LUT / 591 FF; S00\_AXI: 51 LUT / 117 FF)*, **0 BRAM**, **0 DSP**, **0 Latch** | `vivado_proj/reports/utilization_hier.rpt` |
| **Tài nguyên toàn SoC MicroBlaze** | **2.596 LUT (12,48%)**, **138 LUTRAM (1,44%)**, **2.116 FF (5,09%)**, **16 RAMB36 (32,00%)**, **19 IOB (9,05%)**, **1 MMCM**, **4 BUFG** | `vivado_proj/reports/utilization.rpt` |
| **Static Timing Analysis @ 100 MHz** | **WNS = `+0.657 ns`** (`TNS = 0`), **WHS = `+0.026 ns`** (`THS = 0`), **WPWS = `+3.000 ns`** (`TPWS = 0`); Critical Path `8.936 ns` (12 tầng logic) | `vivado_proj/reports/timing_summary.rpt` |
| **Công suất tiêu thụ (Post-Route)** | **Total On-Chip Power = `0.188 W`** (Dynamic `0.126 W` + Static `0.062 W`), Junction Temp **`25.9 °C`** | `vivado_proj/reports/power_routed.rpt` |
| **Design Rule Check (DRC)** | **0 Violations** (0 lỗi, 0 cảnh báo) | `vivado_proj/reports/drc.rpt` |
| **Biên dịch Vitis (`queue_prio_app.elf`, `-Os`)** | **0 lỗi, 0 cảnh báo** — `20.672 byte` (`text=17.228`, `data=292`, `bss=3.152`, chiếm `31,54%` trong 64 KB BRAM) | `vitis_ws/queue_prio_app/Debug/queue_prio_app.elf` |

### Dạng sóng mô phỏng XSim & Sơ đồ Synthesized Schematic

| TEST 2 (`1300..5000 ns`): Nạp đầy 8 mục, Overflow & Pop tăng dần | TEST 3, 4 & 5 (`4850..10000 ns`): FIFO, `PUSH_AUTO_KEY`, Signed 32-bit |
| :---: | :---: |
| ![XSim Wave Test 2](docs/images/xsim_wave_test1_2.png) | ![XSim Wave Test 3-5](docs/images/xsim_wave_test3_4_5.png) |

<details>
<summary>Xem sơ đồ Synthesized Schematic của <code>u_queue_prio_core</code> trên Vivado 2022.2</summary>

![Synthesized Schematic](docs/images/vivado_schematic.jpg)

</details>

---

## 5. Video chạy thực tế trên Kit Digilent Arty A7-35T

Video trình diễn thực tế toàn bộ hệ thống `queue_prio_ip` chạy trên kit **Digilent Arty A7-35T** (tự kiểm thử 6 bài Self-Test qua UART `115200 bps`, thao tác đẩy/lấy/xem/xóa trực tiếp bằng `SW3..SW0`, `BTN3..BTN0` và quan sát trạng thái LED `LD7..LD4`, `LD0 RGB`):

[![Video chạy thực tế queue_prio_ip trên Digilent Arty A7-35T](https://img.youtube.com/vi/kNCl5246Pxs/hqdefault.jpg)](https://youtu.be/kNCl5246Pxs?si=FU6NXh_StkqWOyBO)

- **Xem trực tiếp trên YouTube:** https://youtu.be/kNCl5246Pxs?si=FU6NXh_StkqWOyBO

---

## 6. Trình điều khiển C (Vitis BSP Driver API)

Driver `queue_prio_ip_v1_0` (`queue_prio_ip/ip_repo/queue_prio_ip_1_0/drivers/queue_prio_ip_v1_0/src/`) tự động đóng gói vào `libxil.a` và cung cấp **13 hàm API**:

| Nhóm chức năng | Các hàm API trong `queue_prio_ip.h` |
| :--- | :--- |
| **Khởi tạo & Cấu hình** | `QueuePrio_Init`, `QueuePrio_GetIpId`, `QueuePrio_Clear`, `QueuePrio_ClearErrors`, `QueuePrio_SetConfig`, `QueuePrio_GetConfig`, `QueuePrio_GetStatus` |
| **Thao tác hàng đợi** | `QueuePrio_Push`, `QueuePrio_PushAutoKey`, `QueuePrio_Peek`, `QueuePrio_Pop`, `QueuePrio_PopAndPush` |
| **Gỡ lỗi phần cứng** | `QueuePrio_ReadAllSlots` (quét `VALID_MASK` + 8 cặp thanh ghi `DBG_KEY`/`DBG_DATA`) |

---

## 7. Hướng dẫn chạy mô phỏng, nạp kit & tái tạo dự án

> **Ghi chú đường dẫn:** Thay `<VIVADO_BIN>` (ví dụ `D:\vivado\Vivado\2022.2\bin`) và `<VITIS_BIN>` (ví dụ `D:\vivado\Vitis\2022.2\bin`) theo thư mục cài đặt trên máy bạn.

### A. Nạp nhanh Bitstream + ELF xuống Kit Arty A7-35T (1 lệnh, không cần build lại)
1. Cắm cáp Micro-USB vào cổng **`PROG/UART`** trên kit Digilent Arty A7-35T.
2. Mở Serial Terminal (Vitis Serial Terminal / Tera Term / PuTTY) ở cấu hình **`115200 bps, 8N1, No Flow Control`**.
3. Chạy lệnh:
   ```powershell
   <VITIS_BIN>\xsct.bat scripts\program_and_run.tcl
   ```
4. MicroBlaze sẽ tự động chạy **6 bài Self-Test phần cứng** rồi vào chế độ tương tác song song:
   - **UART CLI:** `p <key> [data]` (Push), `o` (Pop Min), `k` (Peek Min), `d` (Dump 8 slots), `c` (Clear), `s`/`u` (Signed/Unsigned), `t` (chạy lại Self-Test).
   - **Nút nhấn & Công tắc trên bo mạch:** gạt `SW3..SW0` chọn khóa `0..15`, bấm `BTN0` (Push), `BTN1` (Pop), `BTN2` (Peek), `BTN3` (Clear); quan sát `LD7..LD4` và `LD0 RGB`.

### B. Chạy lại mô phỏng RTL & AXI VIP
- **Mô phỏng tự kiểm tra 8.247 checks (Vivado XSim):**
  ```powershell
  <VIVADO_BIN>\vivado.bat -mode batch -source scripts\run_sim.tcl
  ```
  Sau khi chạy xong, có thể nháy đúp `sim\open_wave_gui.bat` để mở giao diện sóng XSim với 14 tín hiệu đã cấu hình sẵn Radix.
- **Kiểm chứng chuẩn bus bằng Xilinx AXI Verification IP (`queue_prio_ip_tb`):**
  Mở `queue_prio_ip_tb\queue_prio_ip_tb.xpr` trên Vivado 2022.2 → **Flow Navigator → SIMULATION → Run Simulation → Run Behavioral Simulation** → `run all` (`286/286 PASS`).

### C. Tái tạo toàn bộ dự án từ đầu (Full Rebuild Flow)
```powershell
# 1. Đóng gói lại Custom IP queue_prio_ip (IP-XACT)
<VIVADO_BIN>\vivado.bat -mode batch -source scripts\package_ip.tcl

# 2. Tái tạo Block Design MicroBlaze + Tổng hợp + Định tuyến + Bitstream + XSA
<VIVADO_BIN>\vivado.bat -mode batch -source scripts\build_vivado.tcl

# 3. Tái tạo Vitis Platform/BSP + biên dịch queue_prio_app.elf
<VITIS_BIN>\xsct.bat scripts\build_vitis.tcl
```

---

## 8. Cấu trúc thư mục kho lưu trữ

```text
queue_prio/
├── queue_prio_ip/                       # Gói Custom IP đầy đủ (ip_repo, edit_queue_prio_ip, managed_ip_project)
│   └── ip_repo/queue_prio_ip_1_0/       # Custom IP-XACT (hdl/, drivers/queue_prio_ip_v1_0/, xgui/, component.xml)
├── queue_prio_ip_tb/                    # Dự án kiểm chứng bằng Xilinx AXI VIP (design_1.bd, queue_prio_ip_tb.sv)
├── sim/
│   ├── tb_queue_prio_ip.sv              # Testbench SystemVerilog tự kiểm tra (AXI4-Lite BFM + Golden Model)
│   ├── open_wave_gui.bat                # Khởi chạy nhanh cửa sổ dạng sóng XSim
│   └── xsim_work/                       # Dạng sóng .wdb/.vcd và gui_wave_setup.tcl đã biên dịch sẵn
├── constraints/
│   └── arty_a7_35t_queue.xdc            # Ràng buộc chân LED LD4..LD7, RGB LD0 & CFGBVS/CONFIG_VOLTAGE
├── sw_src/
│   └── main.c                           # Ứng dụng MicroBlaze (6 Self-Test + UART CLI + SW/BTN)
├── vivado_proj/
│   ├── queue_prio_soc.xpr               # Dự án Vivado 2022.2 tích hợp SoC MicroBlaze
│   ├── queue_prio_soc.srcs/             # Nguồn Block Design design_1.bd và design_1_wrapper.v
│   ├── queue_prio_soc.runs/impl_1/design_1_wrapper.bit  # Bitstream đã tổng hợp sẵn
│   ├── design_1_wrapper.xsa             # Nền tảng phần cứng xuất cho Vitis 2022.2
│   └── reports/                         # timing_summary.rpt, utilization*.rpt, power_routed.rpt, drc.rpt
├── vitis_ws/                            # Workspace Vitis 2022.2 đầy đủ (queue_prio_plat, queue_prio_app, .elf)
├── scripts/                             # Kịch bản tự động hóa Tcl (sim, package, vivado, vitis, program)
├── docs/images/                         # Hình ảnh kỹ thuật chụp từ Vivado 2022.2 hiển thị trên README
├── .gitignore                           # Bộ lọc bỏ file tạm/cache Vivado, Vitis, XSim
└── README.md
```
