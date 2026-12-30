#include "queue_prio_ip.h"

int QueuePrio_Init(QueuePrio_Inst *Inst, UINTPTR BaseAddress)
{
    u32 ip_id;

    if (Inst == NULL) {
        return XST_FAILURE;
    }

    Inst->BaseAddress = BaseAddress;
    Inst->IsReady = 0U;

    ip_id = QueuePrio_ReadReg(BaseAddress, QUEUE_PRIO_REG_IP_ID);
    if (ip_id != QUEUE_PRIO_EXPECTED_IP_ID) {
        return XST_FAILURE;
    }

    QueuePrio_WriteReg(BaseAddress, QUEUE_PRIO_REG_CFG, 0U);
    QueuePrio_WriteReg(BaseAddress, QUEUE_PRIO_REG_DIN_KEY, 0U);
    QueuePrio_WriteReg(BaseAddress, QUEUE_PRIO_REG_DIN_DATA, 0U);
    QueuePrio_WriteReg(BaseAddress, QUEUE_PRIO_REG_CTRL, QUEUE_PRIO_CTRL_CLEAR_MASK);

    Inst->IsReady = XIL_COMPONENT_IS_READY;
    return XST_SUCCESS;
}

u32 QueuePrio_GetIpId(const QueuePrio_Inst *Inst)
{
    return QueuePrio_ReadReg(Inst->BaseAddress, QUEUE_PRIO_REG_IP_ID);
}

void QueuePrio_Clear(const QueuePrio_Inst *Inst)
{
    QueuePrio_WriteReg(Inst->BaseAddress, QUEUE_PRIO_REG_CTRL, QUEUE_PRIO_CTRL_CLEAR_MASK);
}

void QueuePrio_ClearErrors(const QueuePrio_Inst *Inst)
{
    QueuePrio_WriteReg(Inst->BaseAddress, QUEUE_PRIO_REG_CTRL, QUEUE_PRIO_CTRL_CLR_ERR_MASK);
}

void QueuePrio_SetConfig(const QueuePrio_Inst *Inst, u8 SignedMode, u8 DropMaxOnFull)
{
    u32 cfg = 0U;
    if (SignedMode != 0U) {
        cfg |= QUEUE_PRIO_CFG_SIGNED_MASK;
    }
    if (DropMaxOnFull != 0U) {
        cfg |= QUEUE_PRIO_CFG_DROP_MAX_MASK;
    }
    QueuePrio_WriteReg(Inst->BaseAddress, QUEUE_PRIO_REG_CFG, cfg);
}

u32 QueuePrio_GetConfig(const QueuePrio_Inst *Inst)
{
    return QueuePrio_ReadReg(Inst->BaseAddress, QUEUE_PRIO_REG_CFG);
}

void QueuePrio_GetStatus(const QueuePrio_Inst *Inst, QueuePrio_Status *Status)
{
    u32 raw;

    if (Status == NULL) {
        return;
    }

    raw = QueuePrio_ReadReg(Inst->BaseAddress, QUEUE_PRIO_REG_STATUS);
    Status->Empty        = (u8)((raw & QUEUE_PRIO_STAT_EMPTY_MASK)   ? 1U : 0U);
    Status->Full         = (u8)((raw & QUEUE_PRIO_STAT_FULL_MASK)    ? 1U : 0U);
    Status->ErrOverflow  = (u8)((raw & QUEUE_PRIO_STAT_OVF_MASK)     ? 1U : 0U);
    Status->ErrUnderflow = (u8)((raw & QUEUE_PRIO_STAT_UDF_MASK)     ? 1U : 0U);
    Status->PopValid     = (u8)((raw & QUEUE_PRIO_STAT_POP_VAL_MASK) ? 1U : 0U);
    Status->Count        = (u8)((raw & QUEUE_PRIO_STAT_COUNT_MASK) >> QUEUE_PRIO_STAT_COUNT_SHIFT);
    Status->Capacity     = (u8)((raw & QUEUE_PRIO_STAT_CAP_MASK)   >> QUEUE_PRIO_STAT_CAP_SHIFT);
    Status->ValidMask    = (u8)((raw & QUEUE_PRIO_STAT_VMASK_MASK) >> QUEUE_PRIO_STAT_VMASK_SHIFT);
}

int QueuePrio_Push(const QueuePrio_Inst *Inst, u32 Key, u32 Data)
{
    u32 st;

    QueuePrio_WriteReg(Inst->BaseAddress, QUEUE_PRIO_REG_CTRL, QUEUE_PRIO_CTRL_CLR_ERR_MASK);
    QueuePrio_WriteReg(Inst->BaseAddress, QUEUE_PRIO_REG_DIN_KEY, Key);
    QueuePrio_WriteReg(Inst->BaseAddress, QUEUE_PRIO_REG_DIN_DATA, Data);
    QueuePrio_WriteReg(Inst->BaseAddress, QUEUE_PRIO_REG_CTRL, QUEUE_PRIO_CTRL_PUSH_MASK);

    st = QueuePrio_ReadReg(Inst->BaseAddress, QUEUE_PRIO_REG_STATUS);
    return (st & QUEUE_PRIO_STAT_OVF_MASK) ? QUEUE_PRIO_ERR_FULL : XST_SUCCESS;
}

int QueuePrio_PushAutoKey(const QueuePrio_Inst *Inst, u32 Key)
{
    u32 st;

    QueuePrio_WriteReg(Inst->BaseAddress, QUEUE_PRIO_REG_CTRL, QUEUE_PRIO_CTRL_CLR_ERR_MASK);
    QueuePrio_WriteReg(Inst->BaseAddress, QUEUE_PRIO_REG_PUSH_AUTO_KEY, Key);

    st = QueuePrio_ReadReg(Inst->BaseAddress, QUEUE_PRIO_REG_STATUS);
    return (st & QUEUE_PRIO_STAT_OVF_MASK) ? QUEUE_PRIO_ERR_FULL : XST_SUCCESS;
}

int QueuePrio_Peek(const QueuePrio_Inst *Inst, u32 *Key, u32 *Data)
{
    u32 st = QueuePrio_ReadReg(Inst->BaseAddress, QUEUE_PRIO_REG_STATUS);
    if (st & QUEUE_PRIO_STAT_EMPTY_MASK) {
        return QUEUE_PRIO_ERR_EMPTY;
    }

    if (Key != NULL) {
        *Key = QueuePrio_ReadReg(Inst->BaseAddress, QUEUE_PRIO_REG_PEEK_KEY);
    }
    if (Data != NULL) {
        *Data = QueuePrio_ReadReg(Inst->BaseAddress, QUEUE_PRIO_REG_PEEK_DATA);
    }
    return XST_SUCCESS;
}

int QueuePrio_Pop(const QueuePrio_Inst *Inst, u32 *Key, u32 *Data)
{
    u32 st;

    QueuePrio_WriteReg(Inst->BaseAddress, QUEUE_PRIO_REG_CTRL, QUEUE_PRIO_CTRL_CLR_ERR_MASK);
    QueuePrio_WriteReg(Inst->BaseAddress, QUEUE_PRIO_REG_CTRL, QUEUE_PRIO_CTRL_POP_MASK);

    st = QueuePrio_ReadReg(Inst->BaseAddress, QUEUE_PRIO_REG_STATUS);
    if ((st & QUEUE_PRIO_STAT_POP_VAL_MASK) == 0U) {
        return QUEUE_PRIO_ERR_EMPTY;
    }

    if (Key != NULL) {
        *Key = QueuePrio_ReadReg(Inst->BaseAddress, QUEUE_PRIO_REG_POP_KEY);
    }
    if (Data != NULL) {
        *Data = QueuePrio_ReadReg(Inst->BaseAddress, QUEUE_PRIO_REG_POP_DATA);
    }
    return XST_SUCCESS;
}

int QueuePrio_PopAndPush(const QueuePrio_Inst *Inst, u32 InKey, u32 InData,
                         u32 *OutKey, u32 *OutData)
{
    u32 st;

    QueuePrio_WriteReg(Inst->BaseAddress, QUEUE_PRIO_REG_CTRL, QUEUE_PRIO_CTRL_CLR_ERR_MASK);
    QueuePrio_WriteReg(Inst->BaseAddress, QUEUE_PRIO_REG_DIN_KEY, InKey);
    QueuePrio_WriteReg(Inst->BaseAddress, QUEUE_PRIO_REG_DIN_DATA, InData);
    QueuePrio_WriteReg(Inst->BaseAddress, QUEUE_PRIO_REG_CTRL,
                       QUEUE_PRIO_CTRL_PUSH_MASK | QUEUE_PRIO_CTRL_POP_MASK);

    st = QueuePrio_ReadReg(Inst->BaseAddress, QUEUE_PRIO_REG_STATUS);
    if ((st & QUEUE_PRIO_STAT_POP_VAL_MASK) == 0U) {
        return QUEUE_PRIO_ERR_EMPTY;
    }

    if (OutKey != NULL) {
        *OutKey = QueuePrio_ReadReg(Inst->BaseAddress, QUEUE_PRIO_REG_POP_KEY);
    }
    if (OutData != NULL) {
        *OutData = QueuePrio_ReadReg(Inst->BaseAddress, QUEUE_PRIO_REG_POP_DATA);
    }
    return XST_SUCCESS;
}

void QueuePrio_ReadAllSlots(const QueuePrio_Inst *Inst,
                            QueuePrio_Slot Slots[QUEUE_PRIO_CAPACITY])
{
    u32 i;
    u32 st = QueuePrio_ReadReg(Inst->BaseAddress, QUEUE_PRIO_REG_STATUS);
    u8  vmask = (u8)((st & QUEUE_PRIO_STAT_VMASK_MASK) >> QUEUE_PRIO_STAT_VMASK_SHIFT);

    for (i = 0U; i < QUEUE_PRIO_CAPACITY; i++) {
        Slots[i].Valid = (u8)((vmask >> i) & 0x01U);
        Slots[i].Key   = QueuePrio_ReadReg(Inst->BaseAddress, QUEUE_PRIO_REG_DBG_KEY_BASE  + (i * 4U));
        Slots[i].Data  = QueuePrio_ReadReg(Inst->BaseAddress, QUEUE_PRIO_REG_DBG_DATA_BASE + (i * 4U));
    }
}
