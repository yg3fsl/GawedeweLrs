# GawedeweLrs v4.0.1

🌐 **Website:** [yg3fsl.github.io/GawedeweLrs](https://yg3fsl.github.io/GawedeweLrs/) · 📦 **Unduh:** [Releases](https://github.com/yg3fsl/GawedeweLrs/releases/tag/v4.0.1)

Receiver ExpressLRS (ELRS) 2,4 GHz yang hanya memakai **ESP32-C3 SuperMini**, tanpa chip radio LoRa. Sinyal remot diterima lewat radio Wi-Fi di dalam ESP32-C3, lalu dikirim ke flight controller dalam bentuk **CRSF**.

Nama *gawe dewe* artinya "buat sendiri". Proyek ini saya mulai karena ingin mencoba [ChiplessLRS](https://github.com/HoarderSam/ChiplessLRS), tetapi receiver-nya tidak mau tersambung ke remot saya. Dari situ firmware-nya saya kembangkan supaya mendukung ELRS 4.x, bisa menjelaskan kenapa tidak tersambung, dan bisa dipasang dari Windows tanpa mengetik perintah.

GawedeweLrs adalah **versi modifikasi dari ChiplessLRS** karya HoarderSam, dengan lisensi yang sama (GPL-3.0). Ini bukan produk resmi ExpressLRS. Angka v4.0.1 mengikuti versi ELRS yang didukung.

> **Peringatan:** ini receiver eksperimen. Jangkauannya belum pernah diukur dan belum diuji terbang. Lepas baling-baling selama pengujian, dan jangan menerbangkannya di dekat orang.

## English summary

GawedeweLrs turns a bare ESP32-C3 SuperMini into an experimental 2.4 GHz ExpressLRS receiver with CRSF output and link telemetry, with no LoRa chip. It is a modified version of [ChiplessLRS](https://github.com/HoarderSam/ChiplessLRS) by HoarderSam (GPL-3.0). I added ExpressLRS 4.x support, automatic IQ polarity, a diagnosis of failed connections, and a Windows configurator in English and Indonesian. On my hardware with ExpressLRS 4.0.1 both the RC link and the telemetry work well. Set the transmitter to 250 Hz, Wide. It has not been flight tested and its range is unknown.

## Yang saya tambahkan

| Fitur | Keterangan |
|---|---|
| ELRS 4.x | Sudah saya coba dengan ELRS 4.0.1. ELRS 3.x tetap didukung, versinya dicari otomatis |
| Polaritas IQ otomatis | Semua binding phrase bisa dipakai, UID ganjil maupun genap |
| Diagnosis | Membedakan packet rate salah, binding phrase berbeda, dan tidak ada sinyal |
| Configurator Windows | Pasang firmware, isi binding phrase, dan pantau koneksi dari satu menu |

## Perangkat yang digunakan

- ESP32-C3 SuperMini
- Kabel USB data
- Remot atau modul TX ELRS 2,4 GHz
- Flight controller dengan satu UART kosong
- PC Windows 10 atau 11 untuk configurator

## Setting remot

| Pengaturan | Nilai |
|---|---|
| Frekuensi | 2,4 GHz |
| Packet Rate | `250Hz` |
| Switch Mode | `Wide` |
| Versi ELRS | 4.x atau 3.x |

Mode F500, F1000, D250, D500, dan mode "Full" tidak didukung.

## Cara pasang

1. Unduh `GawedeweLrs.zip` dari halaman **Releases**, lalu ekstrak seluruh isinya ke satu folder.
2. Colok ESP32-C3 ke PC dengan kabel USB data.
3. Jalankan `GawedeweLrs.bat`. Tekan **L** untuk bahasa Indonesia.
4. Pilih menu **1** untuk memasang firmware.
5. Isi binding phrase yang sama persis dengan di remot.
6. Pilih menu **3**, lalu nyalakan remot. Receiver mulai mencari setelah sekitar 10 detik.

File `.bat` tidak ditandatangani, jadi Windows bisa menampilkan peringatan. Isinya teks biasa dan bisa dibaca dengan Notepad.

<details>
<summary>Pasang tanpa configurator</summary>

Butuh Python dan esptool (`python -m pip install esptool`). Ganti `COM4` dengan port Anda.

```
python -m esptool --chip esp32c3 --port COM4 write-flash 0x0 firmware/GawedeweLrs-full.bin
```

Untuk update tanpa menghapus binding phrase:

```
python -m esptool --chip esp32c3 --port COM4 write-flash 0x10000 firmware/GawedeweLrs-app.bin
```

Lalu kirim `ELRSPHRASE phrase anda` lewat serial monitor.

</details>

## Menu configurator

| Menu | Fungsi |
|---|---|
| 1 | Pasang atau update firmware |
| 2 | Isi binding phrase dan tampilkan UID |
| 3 | Pantau koneksi: versi ELRS, paket per detik, LQ, dBm, stick, AUX1 |
| 4 | Status receiver |
| 5 | Telemetri ON/OFF |
| 6 | Hapus binding phrase |
| 7 | Pasang ulang dari nol |
| 8 | Ganti port |
| 9 | Wiring ke flight controller |
| A | Tentang dan sumber |
| L | Ganti bahasa |

## Wiring ke flight controller

![Wiring GawedeweLrs](docs/wiring-gawedewelrs.png)

| ESP32-C3 SuperMini | Flight controller | Fungsi |
|---|---|---|
| 5V | 5V | Catu daya |
| G | GND | Ground |
| GPIO21 (TX) | RX UART | Data CRSF |
| GPIO20 (RX) | TX UART | Opsional, belum dipakai firmware ini |

**Penting:**
- Pastikan pad-nya benar-benar 5 V. Tegangan baterai (VBAT) merusak ESP32-C3.
- Jangan colok USB ke ESP32-C3 selama mendapat daya dari flight controller.
- Jauhkan antena dari karbon, VTX, dan kabel baterai.

## Setting Betaflight

1. **Ports:** aktifkan **Serial Rx** di UART yang dipakai, lalu Save.
2. **Receiver:** pilih **Serial (via UART)** dan protokol **CRSF**, lalu Save.
3. **Modes:** pasang **ARM** di **AUX1**. Di ELRS 4.x, channel ini berisi status arm dari remot.
4. Jika stick tidak bergerak, jalankan di CLI:

```
set serialrx_inverted = OFF
set serialrx_halfduplex = OFF
save
```

**Uji failsafe tanpa baling-baling:** arm, naikkan throttle sedikit, lalu matikan remot. Motor harus berhenti. Jika tidak, jangan diterbangkan.

## Kalau tidak tersambung

Buka menu 3 dan tunggu sekitar satu menit.

| Pesan | Yang perlu dilakukan |
|---|---|
| `PACKET RATE-nya salah` | Ubah ke 250Hz dan Wide di Lua ExpressLRS |
| `BINDING PHRASE-nya BERBEDA` | Isi ulang phrase, lalu cocokkan angka terakhir UID |
| `tidak ada sinyal ELRS LoRa` | Periksa RF modul, frekuensi 2,4 GHz, dan packet rate |
| `ada sinyal 250 Hz, tetapi rusak` | Atur jarak 1-2 meter dan jauhkan dari router Wi-Fi |
| `Receiver tidak melaporkan apa-apa` | Update firmware lewat menu 1 |

Saat melaporkan masalah, sertakan `GawedeweLrs-log.txt`. File itu tidak berisi binding phrase atau UID.

## Status pengujian

- **Di alat asli, ELRS 4.0.1:** ESP32-C3 saya tersambung ke remot. Sinyal RC dan data telemetri berjalan dengan baik.
- Firmware diuji di PC lewat simulasi sinyal, dengan pemancar yang memakai kode protokol asli ELRS 3.6.4 dan 4.0.1.
- Configurator diuji dengan board tiruan dalam 30 skenario.

**Yang belum dikonfirmasi:**
- Uji terbang dan jangkauan.
- ELRS 3.x di alat asli. Sejauh ini baru lolos di simulasi.
- Failsafe dan pembacaan CRSF di berbagai flight controller.
- Merek remot dan board ESP32-C3 lain.

**Keterbatasan:**
- Hanya packet rate 250 Hz LoRa, 12 channel.
- Voltase baterai dan GPS tidak dikirim ke remot, hanya kualitas sinyal.
- Telemetri dipancarkan ESP32-C3 di 2,4 GHz. Ikuti aturan frekuensi di tempat Anda. Telemetri bisa dimatikan di menu 5.

Kalau Anda mencobanya, silakan buka **Issue** dan ceritakan hasilnya: tipe remot, versi ELRS, dan jaraknya.

## Struktur repository

```text
GawedeweLrs/
├── README.md
├── LICENSE
├── configurator/   GawedeweLrs.bat
├── firmware/       GawedeweLrs-app.bin, GawedeweLrs-full.bin
├── docs/           halaman web dan diagram wiring
└── esp-sdr-main/   kode sumber firmware
```

Kode receiver ESP32-C3 ada di `esp-sdr-main/main/targets/esp32c3`. Citra di `firmware/` dibuat dari commit `932372e` dengan ESP-IDF `25fe69f946` dan GCC 14.2.0 (newlib). Kode ESP32-S3 ikut dari proyek asal dan tidak saya kembangkan. Untuk ESP32-S3, pakai ChiplessLRS.

## Sumber dan terima kasih

- [ChiplessLRS](https://github.com/HoarderSam/ChiplessLRS) oleh HoarderSam (GPL-3.0), dasar dari proyek ini
- [ESP-SDR](https://espargos.net/espsdr/) oleh ESPARGOS (GPL-3.0), dasar dari ChiplessLRS
- [ExpressLRS](https://github.com/ExpressLRS/ExpressLRS) (GPL-3.0), protokol radionya
- [esptool](https://github.com/espressif/esptool) oleh Espressif (GPL-2.0 atau lebih baru), disertakan di file ZIP

## Lisensi

GPL-3.0, lihat [LICENSE](LICENSE). GawedeweLrs adalah versi modifikasi dari ChiplessLRS, diubah pada Desember 2026, dengan lisensi yang sama.
