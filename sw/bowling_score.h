// AI-assisted portable ten-frame rules. Uses no floating point or platform libraries.
#ifndef BOWLING_SCORE_H
#define BOWLING_SCORE_H
#include <stdint.h>
typedef struct {
    uint8_t rolls[21];
    uint8_t count;
    uint8_t frame;
    uint8_t ball;
    uint8_t remaining;
    uint8_t complete;
} bowling_score;
void bowling_score_init(bowling_score *game);
// Returns 1 only when a legal roll is accepted; rejected rolls leave state intact.
int bowling_score_add(bowling_score *game, unsigned pins);
// Pending cumulative frames are -1; returns the total of fully resolved frames.
int bowling_score_totals(const bowling_score *game, int totals[10]);
#endif
