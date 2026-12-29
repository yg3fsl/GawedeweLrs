/* CRSF frames from a receiver to a flight controller. Portable C. */
#pragma once

#include <stdint.h>

#define CRSF_CHANNELS       16
#define CRSF_CHANNELS_FRAME 26
#define CRSF_LINK_FRAME     14
#define CRSF_LOW            191 /* 1000 us */
#define CRSF_MIDDLE         992 /* 1500 us */

/* channel[] is in CRSF units of 11 bits: 172 to 1811 is 988 to 2012 us. */
void crsf_channels_frame(uint8_t frame[CRSF_CHANNELS_FRAME], const uint16_t channel[CRSF_CHANNELS]);
/* Strength in dBm, below zero. rate is the number of the packet rate, see below. */
void crsf_link_frame(uint8_t frame[CRSF_LINK_FRAME], int dbm, unsigned quality, int snr_db, uint8_t rate);
#define CRSF_RATE_250HZ  7  /* expresslrs_RFrates_e of ExpressLRS 3.x, */
#define CRSF_RATE4_250HZ 27 /* and of 4.x */
/* Channels 15 and 16 as ExpressLRS receivers fill them: link quality and signal strength. */
void crsf_link_channels(uint16_t channel[CRSF_CHANNELS], int dbm, unsigned quality);
