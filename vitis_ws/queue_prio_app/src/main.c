/* ============================================================================
- Ứng dụng   : queue_prio_app (Vitis 2022.2 / MicroBlaze trên Arty A7-35T)
- Mục đích   : Tự động kiểm thử phần cứng + điều khiển tương tác qua UART &
-              Công tắc/Nút nhấn cho queue_prio_ip (Hàng đợi ưu tiên nhỏ nhất 8 phần tử)
- UART       : 115200 bps, 8N1 (Arty A7-35T USB-UART)
- I/O Bo mạch: LD4..LD7 = Số lượng nhị phân COUNT (0..8),
-              LD0 RGB = Xanh dương (Rỗng) / Xanh lá / Đỏ (Đầy)
-              SW3..SW0 = Khóa đầu vào 4-bit (0..15)
-              BTN0=ĐẨY VÀO (PUSH theo SW), BTN1=LẤY MIN (POP),
-              BTN2=XEM MIN (PEEK/DUMP), BTN3=XÓA RỖNG (CLEAR)
- ============================================================================ */

#include "xparameters.h"
#include "xil_printf.h"
#include "xil_types.h"
#include "xstatus.h"
#include "xuartlite_l.h"
#include "xgpio.h"
#include "queue_prio_ip.h"

#define UART_BASEADDR       XPAR_AXI_UARTLITE_0_BASEADDR
#define GPIO_DEVICE_ID      XPAR_AXI_GPIO_0_DEVICE_ID
#define QUEUE_BASEADDR      XPAR_QUEUE_PRIO_IP_0_S00_AXI_BASEADDR

#define GPIO_CH_SWITCHES    1U
#define GPIO_CH_BUTTONS     2U

#define BTN_MASK_PUSH       (1U << 0)  /* BTN0 */
#define BTN_MASK_POP        (1U << 1)  /* BTN1 */
#define BTN_MASK_PEEK       (1U << 2)  /* BTN2 */
#define BTN_MASK_CLEAR      (1U << 3)  /* BTN3 */

#define CMD_BUF_SIZE        64U

static QueuePrio_Inst g_queue;
static XGpio          g_gpio;
static u8             g_signed_mode = 0U;
static u32            g_seq_id      = 1U;

/* Hàm trễ đơn giản dùng vòng lặp chờ (~1 ms với MicroBlaze 100 MHz) */
static void delay_ms(u32 ms)
{
    volatile u32 i, j;
    for (i = 0U; i < ms; i++) {
        for (j = 0U; j < 8000U; j++) {
            __asm__ volatile ("nop");
        }
    }
}

/* In các cờ trạng thái và toàn bộ 8 ô nhớ nội bộ của phần cứng */
static void print_queue_snapshot(void)
{
    QueuePrio_Status st;
    QueuePrio_Slot slots[QUEUE_PRIO_CAPACITY];
    u32 i;

    QueuePrio_GetStatus(&g_queue, &st);
    QueuePrio_ReadAllSlots(&g_queue, slots);

    xil_printf("  [TRANG THAI] So luong=%u/%u | %s%s%s%s | Mat na hop le=0x%02X | Che do=%s\r\n",
               st.Count, st.Capacity,
               st.Empty ? "RONG " : "",
               st.Full  ? "DAY "  : "",
               st.ErrOverflow  ? "LOI_TRAN_DAY " : "",
               st.ErrUnderflow ? "LOI_TRAN_RONG " : "",
               st.ValidMask,
               g_signed_mode ? "CO DAU" : "KHONG DAU");

    xil_printf("  [CAC O NHO ] ");
    for (i = 0U; i < QUEUE_PRIO_CAPACITY; i++) {
        if (slots[i].Valid) {
            if (g_signed_mode) {
                xil_printf("[%u]:(%d,0x%X) ", i, (s32)slots[i].Key, slots[i].Data);
            } else {
                xil_printf("[%u]:(%u,0x%X) ", i, slots[i].Key, slots[i].Data);
            }
        } else {
            xil_printf("[%u]:(--) ", i);
        }
    }
    xil_printf("\r\n");
}

/* ============================================================================
- Bộ kiểm thử phần cứng tự động (6 kịch bản kiểm tra)
- ============================================================================ */
static int run_self_test(void)
{
    int total_fail = 0;
    int rc;
    u32 i, k = 0U, d = 0U;
    QueuePrio_Status st;

    xil_printf("\r\n============================================================\r\n");
    xil_printf("  DANG CHAY BO TU KIEM THU PHAN CUNG TREN queue_prio_ip\r\n");
    xil_printf("============================================================\r\n");

    /* --- Bài test 1: Kiểm tra IP_ID, Xóa rỗng & Lỗi lấy khi rỗng (Underflow) --- */
    QueuePrio_SetConfig(&g_queue, 0U, 0U);
    g_signed_mode = 0U;
    QueuePrio_Clear(&g_queue);
    QueuePrio_GetStatus(&g_queue, &st);

    if (QueuePrio_GetIpId(&g_queue) != QUEUE_PRIO_EXPECTED_IP_ID ||
        !st.Empty || st.Count != 0U || st.Capacity != 8U) {
        xil_printf("[LOI] Test 1a: Trang thai khoi tao khong khop\r\n");
        total_fail++;
    } else {
        rc = QueuePrio_Pop(&g_queue, &k, &d);
        QueuePrio_GetStatus(&g_queue, &st);
        if (rc != QUEUE_PRIO_ERR_EMPTY || !st.ErrUnderflow) {
            xil_printf("[LOI] Test 1b: Khong phat hien loi lay phan tu khi hang doi rong\r\n");
            total_fail++;
        } else {
            QueuePrio_ClearErrors(&g_queue);
            xil_printf("[DAT] Test 1: Kiem tra IP_ID (0x%08X), Xoa rong & phat hien Underflow\r\n",
                       QueuePrio_GetIpId(&g_queue));
        }
    }

    /* --- Bài test 2: Đẩy 8 phần tử chưa sắp xếp, Xem trước, Chặn tràn đầy & Lấy ra theo thứ tự --- */
    {
        const u32 in_k[8]  = {50U, 10U, 80U, 5U, 30U, 99U, 1U, 25U};
        const u32 in_d[8]  = {0xA0U, 0xA1U, 0xA2U, 0xA3U, 0xA4U, 0xA5U, 0xA6U, 0xA7U};
        const u32 exp_k[8] = {1U, 5U, 10U, 25U, 30U, 50U, 80U, 99U};
        const u32 exp_d[8] = {0xA6U, 0xA3U, 0xA1U, 0xA7U, 0xA4U, 0xA0U, 0xA2U, 0xA5U};
        int t2_err = 0;

        for (i = 0U; i < 8U; i++) {
            if (QueuePrio_Push(&g_queue, in_k[i], in_d[i]) != XST_SUCCESS) {
                t2_err++;
            }
        }
        xil_printf("  -> Sau khi day 8 phan tu chua sap xep:\r\n");
        print_queue_snapshot();

        if (QueuePrio_Peek(&g_queue, &k, &d) != XST_SUCCESS || k != 1U || d != 0xA6U) {
            t2_err++;
        }
        /* Lần đẩy thứ 9 phải báo lỗi đầy (Overflow) */
        if (QueuePrio_Push(&g_queue, 0U, 0xBADU) != QUEUE_PRIO_ERR_FULL) {
            t2_err++;
        }
        QueuePrio_ClearErrors(&g_queue);

        for (i = 0U; i < 8U; i++) {
            if (QueuePrio_Pop(&g_queue, &k, &d) != XST_SUCCESS ||
                k != exp_k[i] || d != exp_d[i]) {
                t2_err++;
            }
        }
        if (t2_err == 0) {
            xil_printf("[DAT] Test 2: Sap xep tang dan 8 phan tu, Peek khong xoa, Overflow & Pop\r\n");
        } else {
            xil_printf("[LOI] Test 2: Co %d diem khong khop\r\n", t2_err);
            total_fail += t2_err;
        }
    }

    /* --- Bài test 3: Bảo toàn thứ tự FIFO khi các khóa trùng nhau --- */
    {
        const u32 tie_k[6] = {20U, 10U, 20U, 10U, 20U, 10U};
        const u32 tie_d[6] = {0x101U, 0x201U, 0x102U, 0x202U, 0x103U, 0x203U};
        const u32 exp_k[6] = {10U, 10U, 10U, 20U, 20U, 20U};
        const u32 exp_d[6] = {0x201U, 0x202U, 0x203U, 0x101U, 0x102U, 0x103U};
        int t3_err = 0;

        for (i = 0U; i < 6U; i++) {
            QueuePrio_Push(&g_queue, tie_k[i], tie_d[i]);
        }
        for (i = 0U; i < 6U; i++) {
            if (QueuePrio_Pop(&g_queue, &k, &d) != XST_SUCCESS ||
                k != exp_k[i] || d != exp_d[i]) {
                t3_err++;
            }
        }
        if (t3_err == 0) {
            xil_printf("[DAT] Test 3: Bao toan thu tu FIFO khi trung khoa\r\n");
        } else {
            xil_printf("[LOI] Test 3: Co %d diem khong khop\r\n", t3_err);
            total_fail += t3_err;
        }
    }

    /* --- Bài test 4: Đẩy nhanh 1 lần ghi PUSH_AUTO_KEY & Xóa rỗng CLEAR --- */
    {
        int t4_err = 0;
        QueuePrio_WriteReg(g_queue.BaseAddress, QUEUE_PRIO_REG_DIN_DATA, 0x77U);
        QueuePrio_PushAutoKey(&g_queue, 42U);
        QueuePrio_PushAutoKey(&g_queue, 7U);
        QueuePrio_PushAutoKey(&g_queue, 19U);

        if (QueuePrio_Peek(&g_queue, &k, &d) != XST_SUCCESS || k != 7U || d != 0x77U) {
            t4_err++;
        }
        QueuePrio_Clear(&g_queue);
        QueuePrio_GetStatus(&g_queue, &st);
        if (!st.Empty || st.Count != 0U) {
            t4_err++;
        }
        if (t4_err == 0) {
            xil_printf("[DAT] Test 4: Ghi nhanh 1 chu ky PUSH_AUTO_KEY & lenh CLEAR\r\n");
        } else {
            xil_printf("[LOI] Test 4: Co %d diem khong khop\r\n", t4_err);
            total_fail += t4_err;
        }
    }

    /* --- Bài test 5: Chế độ số có dấu 32-bit (Signed) --- */
    {
        const s32 s_in[6]  = {10, -50, 0, -2147483648, 2147483647, -1};
        const s32 s_exp[6] = {-2147483648, -50, -1, 0, 10, 2147483647};
        int t5_err = 0;

        QueuePrio_SetConfig(&g_queue, 1U, 0U);
        g_signed_mode = 1U;
        for (i = 0U; i < 6U; i++) {
            QueuePrio_Push(&g_queue, (u32)s_in[i], i + 1U);
        }
        for (i = 0U; i < 6U; i++) {
            if (QueuePrio_Pop(&g_queue, &k, &d) != XST_SUCCESS || (s32)k != s_exp[i]) {
                t5_err++;
            }
        }
        QueuePrio_SetConfig(&g_queue, 0U, 0U);
        g_signed_mode = 0U;

        if (t5_err == 0) {
            xil_printf("[DAT] Test 5: So sanh so co dau 32-bit (INT32_MIN..INT32_MAX)\r\n");
        } else {
            xil_printf("[LOI] Test 5: Co %d diem khong khop\r\n", t5_err);
            total_fail += t5_err;
        }
    }

    /* --- Bài test 6: Tự loại phần tử lớn nhất khi đầy (DROP_MAX_ON_FULL) & Pop+Push đồng thời --- */
    {
        int t6_err = 0;
        QueuePrio_SetConfig(&g_queue, 0U, 1U);
        for (i = 1U; i <= 8U; i++) {
            QueuePrio_Push(&g_queue, i * 10U, i);
        }
        /* Đẩy 25 vào [10..80] -> tự động loại bỏ 80 */
        if (QueuePrio_Push(&g_queue, 25U, 0x99U) != XST_SUCCESS) {
            t6_err++;
        }
        /* Thao tác nguyên tử PopAndPush(99) -> lấy ra 10, chèn vào 99 */
        if (QueuePrio_PopAndPush(&g_queue, 99U, 0xAAU, &k, &d) != XST_SUCCESS || k != 10U) {
            t6_err++;
        }
        if (QueuePrio_Peek(&g_queue, &k, &d) != XST_SUCCESS || k != 20U) {
            t6_err++;
        }
        QueuePrio_Clear(&g_queue);
        QueuePrio_SetConfig(&g_queue, 0U, 0U);

        if (t6_err == 0) {
            xil_printf("[DAT] Test 6: Giu Top-8 (DROP_MAX_ON_FULL) & Pop+Push dong thoi\r\n");
        } else {
            xil_printf("[LOI] Test 6: Co %d diem khong khop\r\n", t6_err);
            total_fail += t6_err;
        }
    }

    xil_printf("------------------------------------------------------------\r\n");
    if (total_fail == 0) {
        xil_printf("  TONG KET TU KIEM THU: CA 6 BAI TEST DEU DAT!\r\n");
    } else {
        xil_printf("  TONG KET TU KIEM THU: PHAT HIEN %d LOI!\r\n", total_fail);
    }
    xil_printf("============================================================\r\n\r\n");
    return total_fail;
}

static void print_menu(void)
{
    xil_printf("Cac lenh tuong tac (UART 115200 bps):\r\n");
    xil_printf("  p <khoa> [du_lieu] : Day phan tu vao hang doi (khoa + du lieu tuy chon)\r\n");
    xil_printf("  o                  : Lay phan tu nho nhat ra khoi hang doi (Pop)\r\n");
    xil_printf("  k                  : Xem phan tu nho nhat khong xoa (Peek)\r\n");
    xil_printf("  d                  : Hien thi toan bo 8 o nho phan cung & trang thai\r\n");
    xil_printf("  c                  : Xoa rong hang doi (Clear)\r\n");
    xil_printf("  s / u              : Chuyen che do Co dau / Khong dau (tu xoa hang doi)\r\n");
    xil_printf("  t                  : Chay lai toan bo Bo tu kiem thu phan cung\r\n");
    xil_printf("  h                  : Hien thi lai bang huong dan nay\r\n");
    xil_printf("Dieu khien truc tiep tren bo mach Arty A7-35T:\r\n");
    xil_printf("  SW3..SW0 (0..15) + BTN0=PUSH | BTN1=POP | BTN2=PEEK | BTN3=CLEAR\r\n");
    xil_printf("  LD7..LD4 = So luong nhi phan (0..8) | LD0 RGB = Xanh duong (Rong)/Xanh la/Do (Day)\r\n");
    xil_printf("\r\n> ");
}

/* Bộ phân tích số nguyên gọn nhẹ hỗ trợ hệ thập phân, số âm và hệ thập lục phân 0x */
static int parse_int(const char *s, u32 *out_val, const char **next_ptr)
{
    int neg = 0;
    u32 val = 0U;
    int digits = 0;

    while (*s == ' ' || *s == '\t') {
        s++;
    }
    if (*s == '\0') {
        return 0;
    }
    if (*s == '-') {
        neg = 1;
        s++;
    } else if (*s == '+') {
        s++;
    }

    if (s[0] == '0' && (s[1] == 'x' || s[1] == 'X')) {
        s += 2;
        while ((*s >= '0' && *s <= '9') ||
               (*s >= 'a' && *s <= 'f') ||
               (*s >= 'A' && *s <= 'F')) {
            val <<= 4U;
            if (*s >= '0' && *s <= '9') {
                val |= (u32)(*s - '0');
            } else if (*s >= 'a' && *s <= 'f') {
                val |= (u32)(*s - 'a' + 10);
            } else {
                val |= (u32)(*s - 'A' + 10);
            }
            digits++;
            s++;
        }
    } else {
        while (*s >= '0' && *s <= '9') {
            val = (val * 10U) + (u32)(*s - '0');
            digits++;
            s++;
        }
    }

    if (digits == 0) {
        return 0;
    }
    *out_val = neg ? (u32)(-(s32)val) : val;
    if (next_ptr != NULL) {
        *next_ptr = s;
    }
    return 1;
}

static void handle_uart_command(const char *cmd)
{
    u32 key = 0U, data = 0U;
    const char *rest = NULL;
    int rc;

    while (*cmd == ' ' || *cmd == '\t') {
        cmd++;
    }
    if (*cmd == '\0') {
        xil_printf("> ");
        return;
    }

    switch (cmd[0]) {
        case 'p':
        case 'P':
            /* Bỏ qua từ khóa 'p' hoặc 'push' */
            rest = cmd;
            while (*rest != '\0' && *rest != ' ' && *rest != '\t') {
                rest++;
            }
            if (!parse_int(rest, &key, &rest)) {
                xil_printf("Cach dung: p <khoa> [du_lieu]\r\n");
            } else {
                if (!parse_int(rest, &data, NULL)) {
                    data = g_seq_id++;
                }
                rc = QueuePrio_Push(&g_queue, key, data);
                if (rc == XST_SUCCESS) {
                    if (g_signed_mode) {
                        xil_printf("[DAY VAO] THANH CONG -> khoa=%d, du lieu=0x%X\r\n", (s32)key, data);
                    } else {
                        xil_printf("[DAY VAO] THANH CONG -> khoa=%u, du lieu=0x%X\r\n", key, data);
                    }
                } else {
                    xil_printf("[DAY VAO] BI TU CHOI (HANG DOI DAY / TRAN)\r\n");
                }
                print_queue_snapshot();
            }
            break;

        case 'o':
        case 'O':
            rc = QueuePrio_Pop(&g_queue, &key, &data);
            if (rc == XST_SUCCESS) {
                if (g_signed_mode) {
                    xil_printf("[LAY RA ] NHO NHAT -> khoa=%d, du lieu=0x%X\r\n", (s32)key, data);
                } else {
                    xil_printf("[LAY RA ] NHO NHAT -> khoa=%u, du lieu=0x%X\r\n", key, data);
                }
            } else {
                xil_printf("[LAY RA ] THAT BAI (HANG DOI RONG / UNDERFLOW)\r\n");
            }
            print_queue_snapshot();
            break;

        case 'k':
        case 'K':
            rc = QueuePrio_Peek(&g_queue, &key, &data);
            if (rc == XST_SUCCESS) {
                if (g_signed_mode) {
                    xil_printf("[XEM MIN] NHO NHAT -> khoa=%d, du lieu=0x%X\r\n", (s32)key, data);
                } else {
                    xil_printf("[XEM MIN] NHO NHAT -> khoa=%u, du lieu=0x%X\r\n", key, data);
                }
            } else {
                xil_printf("[XEM MIN] Hang doi dang RONG\r\n");
            }
            break;

        case 'd':
        case 'D':
            print_queue_snapshot();
            break;

        case 'c':
        case 'C':
            QueuePrio_Clear(&g_queue);
            xil_printf("[XOA RONG] Da xoa toan bo hang doi.\r\n");
            print_queue_snapshot();
            break;

        case 's':
        case 'S':
            QueuePrio_Clear(&g_queue);
            QueuePrio_SetConfig(&g_queue, 1U, 0U);
            g_signed_mode = 1U;
            xil_printf("[CHE DO] Da chuyen sang che do CO DAU 32-bit (da xoa hang doi).\r\n");
            break;

        case 'u':
        case 'U':
            QueuePrio_Clear(&g_queue);
            QueuePrio_SetConfig(&g_queue, 0U, 0U);
            g_signed_mode = 0U;
            xil_printf("[CHE DO] Da chuyen sang che do KHONG DAU 32-bit (da xoa hang doi).\r\n");
            break;

        case 't':
        case 'T':
            run_self_test();
            break;

        case 'h':
        case 'H':
        case '?':
            print_menu();
            return;

        default:
            xil_printf("Lenh khong hop le '%s'. Nhap 'h' de xem huong dan.\r\n", cmd);
            break;
    }

    xil_printf("> ");
}

static void handle_board_buttons(u32 btn_rising)
{
    u32 sw_val, key = 0U, data = 0U;
    int rc;

    if (btn_rising & BTN_MASK_PUSH) {
        sw_val = XGpio_DiscreteRead(&g_gpio, GPIO_CH_SWITCHES) & 0x0FU;
        data = g_seq_id++;
        rc = QueuePrio_Push(&g_queue, sw_val, data);
        xil_printf("\r\n[BTN0 DAY VAO] SW=%u (du lieu=0x%X) -> %s\r\n",
                   sw_val, data, (rc == XST_SUCCESS) ? "THANH CONG" : "DAY / TRAN");
        print_queue_snapshot();
        xil_printf("> ");
    } else if (btn_rising & BTN_MASK_POP) {
        rc = QueuePrio_Pop(&g_queue, &key, &data);
        if (rc == XST_SUCCESS) {
            xil_printf("\r\n[BTN1 LAY RA ] NHO NHAT -> khoa=%u, du lieu=0x%X\r\n", key, data);
        } else {
            xil_printf("\r\n[BTN1 LAY RA ] HANG DOI RONG / UNDERFLOW\r\n");
        }
        print_queue_snapshot();
        xil_printf("> ");
    } else if (btn_rising & BTN_MASK_PEEK) {
        rc = QueuePrio_Peek(&g_queue, &key, &data);
        if (rc == XST_SUCCESS) {
            xil_printf("\r\n[BTN2 XEM MIN] NHO NHAT -> khoa=%u, du lieu=0x%X\r\n", key, data);
        } else {
            xil_printf("\r\n[BTN2 XEM MIN] Hang doi dang RONG\r\n");
        }
        print_queue_snapshot();
        xil_printf("> ");
    } else if (btn_rising & BTN_MASK_CLEAR) {
        QueuePrio_Clear(&g_queue);
        xil_printf("\r\n[BTN3 XOA RONG] Da xoa toan bo hang doi.\r\n");
        print_queue_snapshot();
        xil_printf("> ");
    }
}

int main(void)
{
    char cmd_buf[CMD_BUF_SIZE];
    u32  cmd_len  = 0U;
    u32  prev_btn = 0U;

    xil_printf("\r\n\r\n************************************************************\r\n");
    xil_printf("  DIGILENT ARTY A7-35T - DEMO HANG DOI UU TIEN PHAN CUNG\r\n");
    xil_printf("  IP tuy chinh: queue_prio_ip (Hang doi Min-Priority 8 phan tu)\r\n");
    xil_printf("  Dia chi co so: 0x%08X\r\n", (u32)QUEUE_BASEADDR);
    xil_printf("************************************************************\r\n");

    if (QueuePrio_Init(&g_queue, QUEUE_BASEADDR) != XST_SUCCESS) {
        xil_printf("[LOI] Khoi tao queue_prio_ip that bai! Doc duoc IP_ID=0x%08X\r\n",
                   QueuePrio_GetIpId(&g_queue));
        while (1) { }
    }

    if (XGpio_Initialize(&g_gpio, GPIO_DEVICE_ID) != XST_SUCCESS) {
        xil_printf("[CANH BAO] Khoi tao AXI GPIO that bai; che do UART van hoat dong.\r\n");
    } else {
        XGpio_SetDataDirection(&g_gpio, GPIO_CH_SWITCHES, 0x0FU);
        XGpio_SetDataDirection(&g_gpio, GPIO_CH_BUTTONS,  0x0FU);
    }

    /* Chạy tự động toàn bộ bài kiểm thử ngay khi khởi động */
    run_self_test();
    print_menu();

    /* Vòng lặp tương tác chính: quét đồng thời USB-UART và nút nhấn trên Arty A7-35T */
    while (1) {
        /* 1. Quét dữ liệu nhận UART RX (không chặn) */
        if (!XUartLite_IsReceiveEmpty(UART_BASEADDR)) {
            u8 ch = XUartLite_ReadReg(UART_BASEADDR, XUL_RX_FIFO_OFFSET);
            if (ch == '\r' || ch == '\n') {
                xil_printf("\r\n");
                cmd_buf[cmd_len] = '\0';
                handle_uart_command(cmd_buf);
                cmd_len = 0U;
            } else if ((ch == '\b' || ch == 127U) && cmd_len > 0U) {
                cmd_len--;
                xil_printf("\b \b");
            } else if (ch >= 32U && ch < 127U && cmd_len < (CMD_BUF_SIZE - 1U)) {
                cmd_buf[cmd_len++] = (char)ch;
                xil_printf("%c", ch);
            }
        }

        /* 2. Quét nút nhấn trên Arty A7-35T (bắt sườn lên có chống dội phím) */
        {
            u32 cur_btn = XGpio_DiscreteRead(&g_gpio, GPIO_CH_BUTTONS) & 0x0FU;
            u32 rising  = cur_btn & (~prev_btn);
            if (rising != 0U) {
                delay_ms(20U); /* chống dội phím (debounce) */
                if ((XGpio_DiscreteRead(&g_gpio, GPIO_CH_BUTTONS) & rising) == rising) {
                    handle_board_buttons(rising);
                }
            }
            prev_btn = cur_btn;
        }
    }

    return 0;
}
