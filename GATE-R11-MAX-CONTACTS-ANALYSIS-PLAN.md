# GATE R11 — max_contacts=1 vs Multi-Device Analysis Plan (YMax)

**Status:** DEFERRED (PO decision, pasted_content id=b79a).  
**Mode:** PLAN/READ-ONLY. No production SIP settings change without PO execution approval + server access.  
**Server:** 192.168.250.42 UNREACHABLE since ~1 Dey 1405 (2026-12-01). Execution BLOCKED until SSH restored.  
**Reference:** [ASTERISK-COTURN-PORT-RECONCILIATION.md §5](C:\Users\someBody\Desktop\voip-centos\ASTERISK-COTURN-PORT-RECONCILIATION.md).

---

## 1. Scope (R11)

Deferred — do not finalize without documenting product + technical implications. Compare:
- Single-device registration
- Multi-device registration
- Simultaneous ringing behavior
- Registration replacement behavior
- Device/session management
- Asterisk compatibility (PJSIP `max_contacts`)
- Security implications

Provide MVP recommendation, but do NOT change production SIP settings.

**Current observed state:** operator `max_contacts` = 1 (reduced 2→1 to fix 603-Decline/Forked). Multi-browser/multi-device per operator impact UNKNOWN.

---

## 2. Analysis items (design only)

| Dimension | Question |
|-----------|----------|
| Product | Do operators need concurrent registrations on multiple devices? |
| Simultaneous ringing | Ring all registered devices or one? |
| Registration replacement | Does new registration kick out old (max_contacts=1 behavior)? |
| Device/session management | How are stale devices cleaned up? |
| Asterisk compatibility | PJSIP `max_contacts` semantics on Asterisk 20.21 |
| Security | Session hijacking risk with multiple active contacts |
| MVP recommendation | Single-device vs multi-device for initial release |

---

## 3. Constraints
- No SIP `max_contacts` change in production.
- R11 tied to G6 window (PBX config) but deferred — no timeline set by PO.
- No server access until SSH restored.

---

## 4. Open unknowns (server-dependent)
| # | Unknown |
|---|---------|
| U-9 | Container status after 17-day outage (Asterisk/PJSIP running?) |
| U-10 | `pjsip.conf` live content — current `max_contacts` values per endpoint |
| U-12 | Codec mix / device types in production |

---

**Awaiting: PO un-defer decision + restored SSH access + PO execution approval before any SIP change.** Analysis is design-only; no implementation without all.
