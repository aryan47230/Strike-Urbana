// AI-assisted scoring core. Hardware event sequence/ACK belongs in the AXI driver.
#include "bowling_score.h"

void bowling_score_init(bowling_score *game)
{
    for (unsigned i = 0; i < 21; ++i) game->rolls[i] = 0;
    game->count = 0;
    game->frame = 0;
    game->ball = 0;
    game->remaining = 10;
    game->complete = 0;
}

int bowling_score_add(bowling_score *game, unsigned pins)
{
    if (game->complete || game->count >= 21 || pins > game->remaining) return 0;
    unsigned first_tenth = game->count - game->ball;
    game->rolls[game->count++] = (uint8_t)pins;
    if (game->frame < 9) {
        if (game->ball == 0 && pins < 10) {
            game->ball = 1;
            game->remaining = (uint8_t)(10 - pins);
        } else {
            ++game->frame;
            game->ball = 0;
            game->remaining = 10;
        }
        return 1;
    }
    if (game->ball == 0) {
        game->ball = 1;
        game->remaining = (uint8_t)(pins == 10 ? 10 : 10 - pins);
    } else if (game->ball == 1) {
        if (game->rolls[first_tenth] == 10) {
            game->ball = 2;
            game->remaining = (uint8_t)(pins == 10 ? 10 : 10 - pins);
        } else if (pins == game->remaining) {
            game->ball = 2;
            game->remaining = 10;
        } else {
            game->complete = 1;
        }
    } else {
        game->complete = 1;
    }
    return 1;
}

int bowling_score_totals(const bowling_score *game, int totals[10])
{
    unsigned index = 0;
    int total = 0;
    for (unsigned frame = 0; frame < 10; ++frame) totals[frame] = -1;
    for (unsigned frame = 0; frame < 10 && index < game->count; ++frame) {
        unsigned first = game->rolls[index];
        if (frame == 9) {
            if (!game->complete) break;
            while (index < game->count) total += game->rolls[index++];
        } else if (first == 10) {
            if (index + 2 >= game->count) break;
            total += 10 + game->rolls[index + 1] + game->rolls[index + 2];
            ++index;
        } else {
            if (index + 1 >= game->count) break;
            unsigned second = game->rolls[index + 1];
            if (first + second == 10) {
                if (index + 2 >= game->count) break;
                total += 10 + game->rolls[index + 2];
            } else {
                total += (int)(first + second);
            }
            index += 2;
        }
        totals[frame] = total;
    }
    return total;
}
