#ifndef QUEUE_PRIO_IP_H
#define QUEUE_PRIO_IP_H

#ifdef __cplusplus
extern "C" {
#endif

#include "xil_types.h"
#include "xil_io.h"
#include "xstatus.h"

/* ============================================================================
 * Register Offsets (128-Byte AXI4-Lite Register Map)
 * ============================================================================ */
#define QUEUE_PRIO_REG_CTRL           0x00U  /* W   : Command register */
#define QUEUE_PRIO_REG_STATUS         0x04U  /* R   : Status register */
#define QUEUE_PRIO_REG_CFG            0x08U  /* R/W : Configuration register */
#define QUEUE_PRIO_REG_DIN_KEY        0x0CU  /* R/W : Input priority key */
#define QUEUE_PRIO_REG_DIN_DATA       0x10U  /* R/W : Input payload data */
#define QUEUE_PRIO_REG_PUSH_AUTO_KEY  0x14U  /* W   : Write key -> auto PUSH */
#define QUEUE_PRIO_REG_PEEK_KEY       0x18U  /* R   : Minimum key (slot[0]) */
#define QUEUE_PRIO_REG_PEEK_DATA      0x1CU  /* R   : Minimum payload (slot[0]) */
#define QUEUE_PRIO_REG_POP_KEY        0x20U  /* R   : Last popped key */
#define QUEUE_PRIO_REG_POP_DATA       0x24U  /* R   : Last popped payload */
#define QUEUE_PRIO_REG_IP_ID          0x28U  /* R   : Hardware IP ID (0x51500108) */

#define QUEUE_PRIO_REG_DBG_KEY_BASE   0x40U  /* R   : DBG_KEY[0..7]  (0x40..0x5C) */
#define QUEUE_PRIO_REG_DBG_DATA_BASE  0x60U  /* R   : DBG_DATA[0..7] (0x60..0x7C) */

/* Expected Hardware IP ID */
#define QUEUE_PRIO_EXPECTED_IP_ID     0x51500108U
#define QUEUE_PRIO_CAPACITY           8U

/* Driver Status Codes */
#define QUEUE_PRIO_ERR_FULL           XST_FIFO_NO_ROOM
#define QUEUE_PRIO_ERR_EMPTY          XST_NO_DATA

/* CTRL Register Bit Masks */
#define QUEUE_PRIO_CTRL_PUSH_MASK     (1U << 0)
#define QUEUE_PRIO_CTRL_POP_MASK      (1U << 1)
#define QUEUE_PRIO_CTRL_CLEAR_MASK    (1U << 2)
#define QUEUE_PRIO_CTRL_CLR_ERR_MASK  (1U << 3)

/* STATUS Register Bit Masks & Shifts */
#define QUEUE_PRIO_STAT_EMPTY_MASK    (1U << 0)
#define QUEUE_PRIO_STAT_FULL_MASK     (1U << 1)
#define QUEUE_PRIO_STAT_OVF_MASK      (1U << 2)
#define QUEUE_PRIO_STAT_UDF_MASK      (1U << 3)
#define QUEUE_PRIO_STAT_POP_VAL_MASK  (1U << 4)
#define QUEUE_PRIO_STAT_COUNT_SHIFT   8U
#define QUEUE_PRIO_STAT_COUNT_MASK    (0x0FU << QUEUE_PRIO_STAT_COUNT_SHIFT)
#define QUEUE_PRIO_STAT_CAP_SHIFT     16U
#define QUEUE_PRIO_STAT_CAP_MASK      (0x0FU << QUEUE_PRIO_STAT_CAP_SHIFT)
#define QUEUE_PRIO_STAT_VMASK_SHIFT   24U
#define QUEUE_PRIO_STAT_VMASK_MASK    (0xFFU << QUEUE_PRIO_STAT_VMASK_SHIFT)

/* CFG Register Bit Masks */
#define QUEUE_PRIO_CFG_SIGNED_MASK    (1U << 0)
#define QUEUE_PRIO_CFG_DROP_MAX_MASK  (1U << 1)

/* Low-level Register Read/Write Macros */
#define QueuePrio_WriteReg(BaseAddr, RegOffset, Data) \
    Xil_Out32((UINTPTR)(BaseAddr) + (u32)(RegOffset), (u32)(Data))

#define QueuePrio_ReadReg(BaseAddr, RegOffset) \
    Xil_In32((UINTPTR)(BaseAddr) + (u32)(RegOffset))

/* Driver Instance Structure */
typedef struct {
    UINTPTR BaseAddress;
    u32     IsReady;
} QueuePrio_Inst;

/* Parsed Status Structure */
typedef struct {
    u8  Empty;
    u8  Full;
    u8  ErrOverflow;
    u8  ErrUnderflow;
    u8  PopValid;
    u8  Count;
    u8  Capacity;
    u8  ValidMask;
} QueuePrio_Status;

/* Single Slot Snapshot Structure */
typedef struct {
    u8  Valid;
    u32 Key;
    u32 Data;
} QueuePrio_Slot;

/* ============================================================================
 * Public Driver API
 * ============================================================================ */
int  QueuePrio_Init(QueuePrio_Inst *Inst, UINTPTR BaseAddress);
u32  QueuePrio_GetIpId(const QueuePrio_Inst *Inst);
void QueuePrio_Clear(const QueuePrio_Inst *Inst);
void QueuePrio_ClearErrors(const QueuePrio_Inst *Inst);
void QueuePrio_SetConfig(const QueuePrio_Inst *Inst, u8 SignedMode, u8 DropMaxOnFull);
u32  QueuePrio_GetConfig(const QueuePrio_Inst *Inst);
void QueuePrio_GetStatus(const QueuePrio_Inst *Inst, QueuePrio_Status *Status);

int  QueuePrio_Push(const QueuePrio_Inst *Inst, u32 Key, u32 Data);
int  QueuePrio_PushAutoKey(const QueuePrio_Inst *Inst, u32 Key);
int  QueuePrio_Peek(const QueuePrio_Inst *Inst, u32 *Key, u32 *Data);
int  QueuePrio_Pop(const QueuePrio_Inst *Inst, u32 *Key, u32 *Data);
int  QueuePrio_PopAndPush(const QueuePrio_Inst *Inst, u32 InKey, u32 InData,
                          u32 *OutKey, u32 *OutData);
void QueuePrio_ReadAllSlots(const QueuePrio_Inst *Inst,
                            QueuePrio_Slot Slots[QUEUE_PRIO_CAPACITY]);

#ifdef __cplusplus
}
#endif

#endif /* QUEUE_PRIO_IP_H */
