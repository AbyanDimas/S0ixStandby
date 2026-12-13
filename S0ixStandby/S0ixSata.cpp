// S0ixSata.cpp — read-only AHCI link state for the SATA blocker (-s0ixpcidump).
//
// On Tiger Lake and later the PMC lists SATA as powered at the halt while an
// AHCI port is not in a deep link state. Linux enables DevSleep for S0ix by
// default on platforms with ACPI LPS0 (libata: min_power_with_partial and
// DEVSLP), since SATA otherwise keeps SLP_S0 at 0 (#30). macOS's AHCI driver
// does ALPM (Partial / Slumber); whether it uses DevSleep here is unknown.
//
// With -s0ixpcidump this reads, for the PCH AHCI controller (class 01 06):
//   CAP, CAP2 (SDS: DevSleep supported, SADM: aggressive DevSleep), GHC, PI
//   per implemented port: PxCMD (ALPE, ASP), PxSSTS (DET, SPD, IPM),
//   PxSCTL (IPM transitions disallowed), PxDEVSLP (ADSE, DSP, DITO, MDAT)
// at the sleep action, at the halt (MMIO only) and when awake again, and
// publishes "SATA link PM". Nothing is written.

#include "S0ixStandby.hpp"
#include <IOKit/IOLib.h>

#define LOG(fmt, ...)  s0ixLog(fmt, ##__VA_ARGS__)

static inline void snAdd(size_t &n, size_t cap, int r)
{
	if (r <= 0 || cap == 0 || n >= cap) return;
	size_t add = (size_t)r;
	n = (add < cap - n) ? (n + add) : (cap - 1);
}

namespace {
constexpr uint32_t kCap = 0x00, kGhc = 0x04, kPi = 0x0C, kCap2 = 0x24;
constexpr uint32_t kPortBase = 0x100, kPortStride = 0x80;
constexpr uint32_t kPxCmd = 0x18, kPxSsts = 0x28, kPxSctl = 0x2C, kPxDevslp = 0x44;

const char *ipmName(uint32_t ipm)
{
	switch (ipm) {
	case 0: return "no device";
	case 1: return "active";
	case 2: return "Partial";
	case 6: return "Slumber";
	case 8: return "DevSleep";
	default: return "?";
	}
}
}

void S0ixStandby::setupSata()
{
	if (!pciDump) return;
	OSDictionary *match = serviceMatching("IOPCIDevice");
	OSIterator *it = match ? getMatchingServices(match) : nullptr;
	OSSafeReleaseNULL(match);
	if (!it) return;
	IOPCIDevice *found = nullptr;
	while (OSObject *o = it->getNextObject()) {
		IOPCIDevice *dev = OSDynamicCast(IOPCIDevice, o);
		if (!dev || dev->getBusNumber() != 0) continue;
		if (dev->configRead16(kIOPCIConfigVendorID) != 0x8086) continue;
		if ((dev->configRead32(kIOPCIConfigRevisionID) >> 8) != 0x010601) continue;   // AHCI 1.0
		found = dev;
		break;
	}
	if (found) found->retain();
	it->release();
	if (!found) return;
	sataDev = found;
	sataBdf = (uint16_t)((found->getDeviceNumber() << 3) | found->getFunctionNumber());
	sataId = found->configRead32(kIOPCIConfigVendorID);
	const uint32_t bar5 = found->configRead32(kIOPCIConfigBaseAddress5);
	const uint64_t abar = bar5 & ~0xFULL;
	if (!abar || bar5 == 0xFFFFFFFF) { setProperty("SATA link PM", "AHCI BAR5 not assigned"); return; }
	if (IOMemoryDescriptor *md = IOMemoryDescriptor::withPhysicalAddress(abar, 0x800, kIODirectionIn)) {
		sataMap = md->map(kIOMapInhibitCache);
		md->release();
	}
	if (!sataMap) { setProperty("SATA link PM", "AHCI registers not mappable"); return; }
	sataReg = reinterpret_cast<volatile uint32_t *>(sataMap->getVirtualAddress());
	sataPi = sataReg[kPi / 4] & 0xFF;   // ports 0-7 fit the 2 KB mapped
	sataCapture(sataAwake);
	publishSata();
}

// MMIO reads only: also used at the halt.
void S0ixStandby::sataCapture(AhciSnap &s)
{
	s.valid = false;
	if (!sataReg) return;
	s.cap = sataReg[kCap / 4];
	if (s.cap == 0xFFFFFFFF) return;   // controller not decoding (D3 or memory space off)
	s.cap2 = sataReg[kCap2 / 4];
	s.ghc = sataReg[kGhc / 4];
	for (uint32_t p = 0; p < 8; p++) {
		if (!(sataPi & (1u << p))) continue;
		volatile uint32_t *r = sataReg + (kPortBase + p * kPortStride) / 4;
		s.port[p].cmd = r[kPxCmd / 4];
		s.port[p].ssts = r[kPxSsts / 4];
		s.port[p].sctl = r[kPxSctl / 4];
		s.port[p].devslp = r[kPxDevslp / 4];
	}
	s.valid = true;
}

void S0ixStandby::sataSleep()
{
	sataAtHalt.valid = false;
	if (sataReg) sataCapture(sataAtSleep);
}

void S0ixStandby::sataHalt()
{
	if (sataReg) sataCapture(sataAtHalt);
}

void S0ixStandby::publishSata()
{
	if (!sataReg) return;
	sataCapture(sataAwake);
	char buf[900];
	size_t n = 0;
	const AhciSnap &a = sataAwake;
	snAdd(n, sizeof(buf), snprintf(buf + n, sizeof(buf) - n, "00:%02x.%x %04x:%04x",
	      sataBdf >> 3, sataBdf & 7, sataId & 0xFFFF, sataId >> 16));
	if (a.valid)
		snAdd(n, sizeof(buf), snprintf(buf + n, sizeof(buf) - n,
		      ": CAP 0x%08x (SALP %s), CAP2 0x%08x (DevSleep %s, aggressive %s), PI 0x%02x",
		      a.cap, (a.cap >> 26) & 1 ? "yes" : "no", a.cap2,
		      (a.cap2 >> 3) & 1 ? "yes" : "no", (a.cap2 >> 4) & 1 ? "yes" : "no", sataPi));
	for (uint32_t p = 0; p < 8 && n + 1 < sizeof(buf); p++) {
		if (!(sataPi & (1u << p))) continue;
		const AhciSnap *pts[3] = { &sataSnapSleep, &sataSnapHalt, &sataAwake };
		static const char *const kWhen[3] = { "sleep", "halt", "awake" };
		// Skip ports with no device in every capture.
		bool any = false;
		for (const AhciSnap *s : pts) if (s->valid && (s->port[p].ssts & 0xF)) any = true;
		if (!any) continue;
		snAdd(n, sizeof(buf), snprintf(buf + n, sizeof(buf) - n, "; port %u:", p));
		for (int w = 0; w < 3; w++) {
			const AhciSnap *s = pts[w];
			if (!s->valid || (w < 2 && !sataSnapValid)) continue;
			const uint32_t ssts = s->port[p].ssts;
			snAdd(n, sizeof(buf), snprintf(buf + n, sizeof(buf) - n, " %s %s (SSTS 0x%x)",
			      kWhen[w], ipmName((ssts >> 8) & 0xF), ssts));
		}
		const AhciSnap &s = sataSnapValid && sataSnapSleep.valid ? sataSnapSleep : sataAwake;
		const uint32_t cmd = s.port[p].cmd, dv = s.port[p].devslp, sctl = s.port[p].sctl;
		snAdd(n, sizeof(buf), snprintf(buf + n, sizeof(buf) - n,
		      ", PxCMD ALPE %u ASP %u, PxSCTL IPM-disallowed 0x%x, PxDEVSLP 0x%08x (DSP %u, ADSE %u, DITO %u ms, MDAT %u)",
		      (cmd >> 26) & 1, (cmd >> 27) & 1, (sctl >> 8) & 0xF, dv,
		      (dv >> 1) & 1, dv & 1, (dv >> 15) & 0x3FF, (dv >> 10) & 0x1F));
	}
	setProperty("SATA link PM", buf);
}
