# Data

## Source

Real-life event log of an information system managing road traffic fines.

- **Dataset:** Road Traffic Fine Management Process
- **Creators:** de Leoni, M. (Massimiliano); Mannhardt, Felix
- **Publisher:** 4TU.ResearchData (Eindhoven University of Technology)
- **DOI:** [10.4121/uuid:270fd440-1057-4fb9-89a9-b699b47990f5](https://doi.org/10.4121/uuid:270fd440-1057-4fb9-89a9-b699b47990f5)
- **Citation:** de Leoni, M. (Massimiliano); Mannhardt, Felix. Road Traffic Fine Management Process. Version 1. 4TU.ResearchData. dataset. https://doi.org/10.4121/uuid:270fd440-1057-4fb9-89a9-b699b47990f5
- **Licence:** 4TU General Terms of Use ([terms](https://doi.org/10.4121/resource:terms_of_use)). The dataset metadata marks the rights as public. `DATA.xml` is included unchanged. The event log itself is not stored in this GitHub repository; download it from 4TU.ResearchData with the script below. Neither file is relicensed by this repository.

## Files

| File | Size (bytes) | MD5 | In the published repository |
|---|---:|---|---|
| `Road_Traffic_Fine_Management_Process.xes.gz` | 3,454,978 | `dc4cae9a592938af92932ca6c043baeb` | No. Download from 4TU.ResearchData; the file is unchanged from 4TU |
| `DATA.xml` | 6,128 | `9ab41266e9d6d75fa4fe612bd140fbbf` | Yes, unchanged from 4TU |
| `events.csv` | 30,602,373 | `b579ce5ca618feb13293a077d6f4adb8` | No, rebuilt by `scripts/prepare_events.py` |

The log contains **150,370** cases and **561,470** events, from 2000-01-01 to 2013-06-18.

## Download

`DATA.xml` is included. The binary event log is not stored on GitHub. Download both 4TU files with:

```bash
python scripts/download_data.py
```

The script downloads the dataset zip from
https://data.4tu.nl/ndownloader/items/806acd1a-2bf2-4e39-be21-69b8cad10909/versions/1
and checks the MD5 of both files. Manual route: open the DOI page, download the data files, and place `Road_Traffic_Fine_Management_Process.xes.gz` and `DATA.xml` in this folder.

Then build the flat event log:

```bash
python scripts/prepare_events.py
```

## events.csv schema

| Column | Description |
|---|---|
| `case_id` | Fine identifier (trace `concept:name`) |
| `event_seq` | Position of the event in the trace, starting at 1 |
| `activity` | Activity name (`concept:name`), one of 11 activities |
| `event_date` | Europe/Rome calendar date (YYYY-MM-DD) |
| `resource` | Resource on `Create Fine` (`org:resource`) |
| `amount` | Fine amount |
| `payment_amount` | Amount of this payment (`paymentAmount`) |
| `total_payment_amount` | Cumulative payment total (`totalPaymentAmount`) |
| `expense` | Postal expense on `Send Fine` |
| `article` | Legal article of the offence |
| `points` | Licence points |
| `vehicle_class` | Vehicle class |
| `dismissal` | Dismissal code on `Create Fine` (`NIL` if none) |
| `notification_type` | Notification type |
| `last_sent` | Last sent attribute (`lastSent`) |

Empty attributes are written as empty fields and loaded as NULL.

## Known data notes

- Timestamps are local midnight (+01:00 or +02:00). They are converted to the local calendar date.
- Several events can share a date within one case; the trace order is used.
- Fines created in 2012-2013 are right-censored because the log ends on 2013-06-18.
- `Send for Credit Collection` records a handover, not the amount recovered by the agency.
