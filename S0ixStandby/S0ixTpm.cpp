// S0ixTpm.cpp — firmware TPM (Intel PTT) CRB idle + locality release.
//
// Intel PTT runs on the CSME. When the firmware (or a measured-boot loader)
// leaves the TPM's locality 0 assigned and the TPM out of idle, nothing in
// macOS releases it (no TPM driver), and the CSME keeps its power requests:
// CSE / SUSRAM / RTC / PSF stay on and SLP_S0 never counts. On Linux,
// tpm_crb releases them at probe (tpm_chip_stop: go idle, then relinquish the
// locality). Comet Lake-U, #22: with PTT disabled in the BIOS, SLP_S0 98.7 %;
// a plain CRB read woke the CSME again under Linux.
//
// Without -s0ixtpmidle this file only reports the ACPI TPM2 table (no MMIO
// access: any CRB access wakes the CSME). With it, once at start:
//   read LOC_STATE / CTRL_STS, CTRL_REQ = goIdle (wait CTRL_REQ bit 1 clear),
//   LOC_CTRL = relinquish (wait LOC_STATE locAssigned clear), read both again.
// The CRB is not touched again. No command, key or PCR is involved.
//
// Register layout (TCG PC Client PTP CRB, as Linux drivers/char/tpm/tpm_crb.c):
//   locality 0 at the page base: LOC_STATE 0x00, LOC_CTRL 0x08, LOC_STS 0x0C
//   control area at TPM2.ControlAreaAddress, normally base + 0x40:
//   CTRL_REQ +0x00, CTRL_STS +0x04
// Start methods (TPM2 table offset 48): 6 memory-mapped, 7 CRB. Linux skips
// go idle for 2 (ACPI start), 8 (CRB + ACPI start) and 11 (Arm SMC); so here.

#include "S0ixStandby.hpp"
#include <IOKit/IOLib.h>
#include <libkern/OSByteOrder.h>

#define LOG(fmt, ...)  s0ixLog(fmt, ##__VA_ARGS__)

namespace {
constexpr uint32_t kLocState = 0x00, kLocCtrl = 0x08;
constexpr uint32_t kLocAssigned = 1u << 1, kRegValid = 1u << 7;
constexpr uint32_t kLocCtrlRelinquish = 1u << 1;
constexpr uint32_t kCtrlReq = 0x00, kCtrlSts = 0x04;     // from the control area
constexpr uint32_t kReqGoIdle = 1u << 1;
constexpr uint32_t kStsIdle = 1u << 1, kStsError = 1u << 0;

const char *smName(uint32_t sm)
{
	switch (sm) {
	case 2: return "ACPI start";
	case 6: return "memory-mapped";
	case 7: return "CRB";
	case 8: return "CRB + ACPI start";
	case 11: return "CRB + Arm SMC";
	default: return "other";
	}
}

// Wait until (reg & mask) == value, up to ms milliseconds (Linux TIMEOUT_C 200 ms).
bool waitReg(volatile uint32_t *reg, uint32_t mask, uint32_t value, uint32_t ms)
{
	for (uint32_t i = 0; i <= ms * 10; i++) {
		if ((*reg & mask) == value) return true;
		IODelay(100);
	}
	return false;
}
}

void S0ixStandby::setupTpm()
{
	const OSData *t = acpiTable("TPM2");
	if (!t || t->getLength() < 52) {
		setProperty("TPM CRB", tpmIdle ? "no TPM2 table: -s0ixtpmidle has nothing to do" : "no TPM2 table");
		return;
	}
	const uint8_t *b = static_cast<const uint8_t *>(t->getBytesNoCopy());
	const uint64_t ctrl = OSReadLittleInt64(b, 40);
	const uint32_t sm = OSReadLittleInt32(b, 48);
	char buf[300];
	if (!tpmIdle) {
		snprintf(buf, sizeof(buf), "TPM2 table: control area 0x%llx, start method %u (%s); not touched (-s0ixtpmidle)",
		         (unsigned long long)ctrl, sm, smName(sm));
		setProperty("TPM CRB", buf);
		return;
	}
	if (sm != 6 && sm != 7 && sm != 8) {
		snprintf(buf, sizeof(buf), "start method %u (%s): not a CRB this flag handles", sm, smName(sm));
		setProperty("TPM CRB", buf);
		return;
	}
	if (!ctrl || (ctrl & 0xFFF) > 0xFF0) {
		snprintf(buf, sizeof(buf), "TPM2 table: control area 0x%llx, start method %u (%s): no CRB to release (PTT off, or a discrete TPM)",
		         (unsigned long long)ctrl, sm, smName(sm));
		setProperty("TPM CRB", buf);
		return;
	}
	const uint64_t page = ctrl & ~0xFFFULL;
	IOMemoryMap *map = nullptr;
	if (IOMemoryDescriptor *md = IOMemoryDescriptor::withPhysicalAddress(page, 0x1000, kIODirectionInOut)) {
		map = md->map(kIOMapInhibitCache);
		md->release();
	}
	if (!map) {
		snprintf(buf, sizeof(buf), "CRB page 0x%llx not mappable", (unsigned long long)page);
		setProperty("TPM CRB", buf);
		return;
	}
	const uintptr_t va = map->getVirtualAddress();
	volatile uint32_t *creq = reinterpret_cast<volatile uint32_t *>(va + (ctrl & 0xFFF) + kCtrlReq);
	volatile uint32_t *csts = reinterpret_cast<volatile uint32_t *>(va + (ctrl & 0xFFF) + kCtrlSts);
	// The locality registers exist when the control area sits at page + 0x40.
	const bool head = (ctrl & 0xFFF) == 0x40;
	volatile uint32_t *lstate = head ? reinterpret_cast<volatile uint32_t *>(va + kLocState) : nullptr;
	volatile uint32_t *lctrl = head ? reinterpret_cast<volatile uint32_t *>(va + kLocCtrl) : nullptr;

	const uint32_t locBefore = head ? *lstate : 0, stsBefore = *csts;
	const char *idleRes = "skipped (start method)";
	if (sm != 8) {
		if (stsBefore & kStsIdle) idleRes = "already idle";
		else {
			*creq = kReqGoIdle;
			idleRes = waitReg(creq, kReqGoIdle, 0, 200) ? "go idle done" : "go idle timed out";
		}
	}
	const char *locRes = "no locality registers";
	if (head) {
		if (!(locBefore & kLocAssigned)) locRes = "no locality assigned";
		else {
			*lctrl = kLocCtrlRelinquish;
			locRes = waitReg(lstate, kLocAssigned | kRegValid, kRegValid, 200)
				? "locality relinquished" : "relinquish timed out";
		}
	}
	const uint32_t locAfter = head ? *lstate : 0, stsAfter = *csts;
	map->release();

	snprintf(buf, sizeof(buf),
	         "-s0ixtpmidle at start: CRB 0x%llx (%s); LOC_STATE 0x%02x -> 0x%02x, CTRL_STS 0x%x -> 0x%x%s; %s, %s",
	         (unsigned long long)ctrl, smName(sm), locBefore, locAfter, stsBefore, stsAfter,
	         (stsAfter & kStsError) ? " (TPM error bit)" : "", idleRes, locRes);
	setProperty("TPM CRB", buf);
	LOG("TPM %s", buf);
}
