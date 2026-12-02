# Acceptance traceability

Test identifiers are planned obligations, not implemented tests. Each row points to its precise scenario in docs/specs. Split compound rows into individually asserted paths, including failure alternatives. Attach results per alternative before release.

| Acceptance | Product | Unit / CI UI case | CI platform / manual evidence |
|---|---|---|
| S00-A01 | P01 P03 P07 P18 P19 P21 P22 | Unit-S00-A01 (2 cases), Integration-S00-A01 | Local unit green 2026-12-02 (iPhone 14 sim, iOS 16.2); CI not run; iPhone 13 launch pending |
| S00-A02 | P18 P19 | Unit-S00-A02 (3 cases), UI-S00-A02 | Local unit green 2026-12-02; owner-run sim launch screenshot; CI UI not run |
| S00-A03 | P03 | Unit-S00-A03, Integration-S00-A03, UI-S00-A02 | Unit green locally; integration and UI cases written, CI not run |
| S01-A01 | P07 P11 | Unit-S01-A01, UI-S01-A01 | Photos seeded simulator / device permission matrix; planned |
| S01-A02 | P11 | Unit-S01-A02, UI-S01-A02 | Photos seeded simulator / device permission matrix; planned |
| S01-A03 | P12 P20 | Unit-S01-A03, UI-S01-A03 | Photos seeded simulator / device permission matrix; planned |
| S01-A04 | P11 P12 | Unit-S01-A04, UI-S01-A04 | Photos seeded simulator / device permission matrix; planned |
| S01-A05 | P11 P20 | Unit-S01-A05, UI-S01-A05 | Photos seeded simulator / device permission matrix; planned |
| S02-A01 | P06 P14 | Unit-S02-A01, UI-S02-A01 | PhotoKit rendition changes / physical gestures; planned |
| S02-A02 | P06 | Unit-S02-A02, UI-S02-A02 | PhotoKit rendition changes / physical gestures; planned |
| S02-A03 | P08 P09 | Unit-S02-A03, UI-S02-A03 | PhotoKit rendition changes / physical gestures; planned |
| S02-A04 | P08 | Unit-S02-A04, UI-S02-A04 | PhotoKit rendition changes / physical gestures; planned |
| S03-A01 | P04 P05 P15 P16 | Unit-S03-A01, UI-S03-A01 | Photos favorite readback / physical haptics; planned |
| S03-A02 | P04 P05 P13 | Unit-S03-A02, UI-S03-A02 | Photos favorite readback / physical haptics; planned |
| S03-A03 | P05 P13 | Unit-S03-A03, UI-S03-A03 | Photos favorite readback / physical haptics; planned |
| S03-A04 | P04 P05 | Unit-S03-A04, UI-S03-A04 | Photos favorite readback / physical haptics; planned |
| S03-A05 | P02 P15 | Unit-S03-A05, UI-S03-A05 | Photos favorite readback / physical haptics; planned |
| S04-A01 | P04 P05 P10 | Unit-S04-A01, UI-S04-A01 | Real deletion consent / interruption drill; planned |
| S04-A02 | P05 P02 | Unit-S04-A02, UI-S04-A02 | Real deletion consent / interruption drill; planned |
| S04-A03 | P02 P12 | Unit-S04-A03, UI-S04-A03 | Real deletion consent / interruption drill; planned |
| S04-A04 | P02 P17 | Unit-S04-A04, UI-S04-A04 | Real deletion consent / interruption drill; planned |
| S04-A05 | P02 P17 | Unit-S04-A05, UI-S04-A05 | Real deletion consent / interruption drill; planned |
| S05-A01 | P11 P15 P16 | Unit-S05-A01, UI-S05-A01 | Seeded inserts and limited scope / external edits; planned |
| S05-A02 | P09 P20 | Unit-S05-A02, UI-S05-A02 | Seeded inserts and limited scope / external edits; planned |
| S05-A03 | P15 P16 P17 | Unit-S05-A03, UI-S05-A03 | Seeded inserts and limited scope / external edits; planned |
| S05-A04 | P15 P16 | Unit-S05-A04, UI-S05-A04 | Seeded inserts and limited scope / external edits; planned |
| S05-A05 | P02 P08 P10 P15 | Unit-S05-A05, UI-S05-A05 | Seeded inserts and limited scope / external edits; planned |
| S05-A06 | P17 | Unit-S05-A06, UI-S05-A06 | Seeded inserts and limited scope / external edits; planned |
| S06-A01 | P01 P03 P12 P21 P22 | Unit-S06-A01, UI-S06-A01 | Device Instruments and accessibility pass; planned |
| S06-A02 | P05 P14 P18 P19 | Unit-S06-A02, UI-S06-A02 | Device Instruments and accessibility pass; planned |
| S06-A03 | P20 P21 | Unit-S06-A03, UI-S06-A03 | Device Instruments and accessibility pass; planned |
| S06-A04 | P01 P02 P03 | Unit-S06-A04, UI-S06-A04 | Device Instruments and accessibility pass; planned |
