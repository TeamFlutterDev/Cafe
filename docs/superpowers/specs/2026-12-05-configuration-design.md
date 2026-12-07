# Configuration — What the Restaurant Can Set

**Date:** 2026-12-05
**Status:** Requirements for review. No code.
**Applies to:** Cloud and Local mode (except §8, Local only).
**Locked UIs not affected:** counter flow, reports, local-mode setup previews stay as approved. These settings only feed them.

**Where each setting lives**

| Scope | Stored in | Example |
|---|---|---|
| Restaurant (shared by all devices) | `company_settings`, `print_config`, `number_series` | bill prefix, GST, discounts |
| Per device | `device.settings` (local) / shared preferences (cloud) | which printer this phone uses, kitchen chime |
| Per printer | `printer` + `printer_route` (new) | kitchen printer IP, which categories it prints |

---

## 1. Bill & KOT numbering

| Setting | Default | Notes |
|---|---|---|
| Bill prefix | company code (cloud) / device prefix `P1`, `D1` (local) | |
| Include financial year | ✅ on, `2026-27` | decided |
| FY starts | 1 April | |
| Number of digits | 6 → `000124` | |
| **Numbering mode** | **Common** | **Decided: admin chooses.** Common = one running series for all devices (`CAFE/2026-27/000124`). Device-wise = each device its own series (`CAFE/P1/2026-27/000124`). In Local + Common, a device that can't reach the server bills with its device series until it reconnects (billing never stops). Cloud always common. |
| **KOT numbering** | Common, `K0042`, daily reset | **Decided: configured like the bill**: prefix, digits, separator, common / device-wise (`P1-K0042`), reset daily / every FY / never, start 1. |
| Starting number | **always 1** | Decided: new clients always start from 1. No "continue from old software" setting. |
| Separate series for Takeaway / Delivery | off | e.g. `TA/2026-27/000012` |
| KOT prefix / reset | device prefix, resets daily | short for the kitchen |

The number is never edited by hand, so duplicates are impossible.

Stored in **`number_series`** (new): series_key (`bill`, `bill_takeaway`, `kot`), device_id (local), fy, prefix, digits, next_value.

---

## 2. Printers

**Today the app only prints through the system print dialog (PDF).** That is too slow for a counter. Direct printing to thermal printers is needed:

| Connection | Used by |
|---|---|
| **LAN / Wi-Fi** (IP + port 9100) | best for kitchen and counter; any device can print to it |
| **USB** | Windows counter PC |
| **Bluetooth** | phones / small portable printers |
| System print dialog (A4/A5) | reports, and as a fallback |

**Decided: all four connection types are supported.**

### 2.1 Printer list (`printer`, new)
| Setting | Example |
|---|---|
| Name | Counter, Kitchen, Juice bar |
| Connection & address | LAN `192.168.1.50:9100` / USB / Bluetooth |
| Paper width | 80 mm (48 chars) / 58 mm (32 chars) |
| Cut paper after print | on |
| Open cash drawer | on for counter printer, cash bills only |
| Beep | on for kitchen printer |
| Print local-language names (Tamil etc.) | off. When on, prints as an image (slower, but works on all printers) |
| **Test print** button | |

### 2.2 Routing: what prints where (`printer_route`, new)
| Setting | Example |
|---|---|
| **KOT printer by category** | Tiffin, Meals → Kitchen; Beverages → Juice bar |
| Default KOT printer | Kitchen (for categories not set) |
| Bill printer per device | Counter PC → Counter printer; Phone P2 → Counter printer |
| **One KOT is split by printer**: the items of each printer print on their own slip, with the same KOT number | |

**Decided: both modes supported.** One printer only (everything to the default KOT printer) **or** routing by category (each kitchen gets only its items). A restaurant with one printer just leaves routing empty.

### 2.3 When to print
| Setting | Default |
|---|---|
| Auto-print KOT on Send | on |
| Auto-print bill on Settle | on |
| KOT copies / bill copies | 1 / 1 |
| Print CANCEL slip to the kitchen | on (always to the same printer as the original item) |
| Reprint marked **"DUPLICATE"** | on (always) |

### 2.4 Bill layout
| Setting | Default |
|---|---|
| Logo | on |
| Header lines (name, address, phone) | from company |
| GSTIN | on if GST |
| **FSSAI licence no.** | on. **Required on food bills in India** |
| HSN per line | off |
| Show table, covers, guests (pax), waiter | on |
| Tax breakup (CGST / SGST) | on |
| **UPI QR with bill amount** | on if a UPI ID is set |
| Footer text | "Thank you, visit again" |
| "Print bill only" mark | prints "NOT PAID" at the top |

### 2.5 KOT layout
| Setting | Default |
|---|---|
| Big table number + cover | on |
| Waiter name, time, KOT no. | on |
| Item notes ("less spicy") | on, bold |
| Use kitchen name instead of full name | on |
| CANCEL slip | big "CANCEL" heading + reason |

---

## 3. Tax & charges

| Setting | Default | Notes |
|---|---|---|
| GST registered | yes | |
| **GST type** | Regular | **Decided: Regular / Composition / No GST all supported.** Regular = "Tax Invoice" with CGST+SGST. Composition = "Bill of Supply", no GST on bill, line "Composition taxable person, not eligible to collect tax", GSTIN still printed. No GST = plain bill, no GSTIN. |
| Prices include GST | no | per item can override (already in the item form) |
| Round off | nearest ₹1 | |
| Service charge | **off** | optional only, never forced (Indian consumer rules) |
| Packing charge | ₹0 | takeaway / delivery only |

---

## 4. Ordering & billing

| Setting | Default |
|---|---|
| Waiter mode | own device (decided) |
| Ask guests (pax) when opening a table | yes, default 1 |
| Discount presets | 5 / 10 / 15 % |
| Custom discount allowed | yes |
| Max discount without manager | 15 % |
| Cancel reasons | the 4 locked reasons, editable |
| Payment modes on | Cash, UPI, Card |
| Default payment mode | Cash |
| **UPI ID** (for the QR on bills) | — |
| Paid tables stay visible | 3 minutes |
| Item timings on | yes (uses Menu Timings) |

---

## 5. Kitchen

| Setting | Scope | Default |
|---|---|---|
| Chime on/off, sound | per device | on, "Bell" |
| Cancel-slip alert sound | per device | different sound |
| Repeat chime until a KOT is seen | per device | off |
| Mark KOT late after | restaurant | 15 minutes (turns red) |
| Kitchen screen or printer only | per device | both |

---

## 6. Business day & region

| Setting | Default |
|---|---|
| Day cut-off | 04:00 (bills after midnight count for the previous day) |
| Timezone | Asia/Kolkata |
| Currency | ₹ INR |
| Report paper | A4 (A5 option) |

---

## 7. Security

| Setting | Default |
|---|---|
| Auto-lock screen after idle | 10 minutes (counter), off (kitchen) |
| Manager approval needed for | discount over max, cancel after bill printed, reprint |
| Offline login valid | 7 days |

---

## 8. Local mode only

| Setting | Default |
|---|---|
| Server IP / port / database / user | set at installation |
| Admin PIN (our team) | set at installation |
| Auto-sync every | 30 seconds |
| Remove synced data from devices after | 7 days |
| **Daily backup** time / folder / keep | 23:30 / `D:\RasaBhojanBackup` / 30 days |
| Backup to a USB drive / Google Drive too | optional |

---

## 9. Schema additions (to add in the schema docs after approval)

- `number_series` (§1)
- `printer`, `printer_route` (§2)
- `company_settings`: + gst_type, fssai_no, upi_id, payment_modes, default_payment_mode, packing_charge, service_charge_percent, ask_pax, paid_table_visible_minutes, kot_late_minutes, auto_lock_minutes, manager_approval rules
- `print_config`: + show_fssai, show_upi_qr, show_waiter, show_pax, kot_use_kitchen_name, unpaid_mark
- Supabase: the same, as additions only.
