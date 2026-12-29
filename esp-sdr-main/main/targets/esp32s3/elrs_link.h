/* ExpressLRS 3.x and 4.x flight link rules on 2.4 GHz: packet CRC and hop sequence. Portable C. */
#pragma once

#include <stdbool.h>
#include <stdint.h>

#define ELRS_HOPS         240
#define ELRS_SYNC_CHANNEL 41
#define ELRS_CHANNELS     12

/* uid is bytes 2 to 5 of the binding UID. Channel n is at 2400.4 + n MHz. */
void elrs_hop_sequence(const uint8_t uid[4], uint8_t sequence[ELRS_HOPS]);
/* -1 for a wrong CRC, else 0, or the 1-based slot in the dwell that an RC packet is keyed with. */
int elrs_check(const uint8_t data[8], const uint8_t uid[4], unsigned hop);

/* ExpressLRS 4.x moved the sync channel and keys every packet but sync with the packet counter
 * (nonce). version is 3 or 4. */
unsigned elrs_sync_channel(unsigned version);
void elrs_hop_sequence_of(unsigned version, const uint8_t uid[4], uint8_t sequence[ELRS_HOPS]);
/* The nonce that a 4.x packet is keyed with, 0 for a sync packet, -1 for a wrong CRC. */
int elrs4_check(const uint8_t data[8], const uint8_t uid[4]);
/* The version, 3 or 4, of the transmitter of a sync packet, whatever its UID is, or 0 for other
 * packets. tail gets the last two bytes of that UID, without the upper two bits of the first. */
unsigned elrs_sync_origin(const uint8_t data[8], uint8_t tail[2]);
/* The 4.x link statistics. confirm acknowledges uplink data, see elrs4_uplink. */
void elrs4_link_stats(uint8_t data[8], const uint8_t uid[4], uint8_t nonce, bool confirm, unsigned quality,
                      unsigned weakness_dbm, int snr_db);

/* The transmitter repeats uplink data (menus, VTX settings) until it is acknowledged, in every
 * other packet and with telemetry at 1:2. The data is not used here, but without an
 * acknowledgement this would halve the rate of control packets for good. Start with zeros. */
typedef struct {
    uint8_t expected; /* next package less 1 */
    uint8_t last[6];  /* the last one taken: index and payload */
    bool confirm;
    int64_t taken_us;
} elrs4_uplink_t;
void elrs4_uplink(elrs4_uplink_t *u, const uint8_t data[8], int64_t now_us);

/* Pulse lengths in us from an RC packet, as an ExpressLRS receiver computes them. A packet holds
 * channels 1 to 5 and at most one other, which depends on the nonce in Wide switch mode. The
 * rest of us[] keeps its values. The telemetry ratio is 1:denominator, 1 if off. For 4.x packets
 * give 2, since a telemetry bit always takes one from the switch there. */
void elrs_channels(const uint8_t data[8], uint8_t nonce, unsigned denominator, bool hybrid,
                   uint16_t us[ELRS_CHANNELS]);
/* The same in CRSF units, 172 to 1811. They are never 0. */
void elrs_channels_crsf(const uint8_t data[8], uint8_t nonce, unsigned denominator, bool hybrid,
                        uint16_t crsf[ELRS_CHANNELS]);
/* Makes the telemetry packet with link statistics: link quality in percent, signal strength as a
 * positive number of dB below 1 mW, signal to noise ratio. */
void elrs_link_stats(uint8_t data[8], const uint8_t uid[4], unsigned quality, unsigned weakness_dbm, int snr_db);
