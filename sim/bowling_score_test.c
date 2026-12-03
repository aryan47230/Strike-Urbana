#include "../sw/bowling_score.h"
#define CHECK(value) do { if (!(value)) return __LINE__; } while (0)

int run_score_tests(void)
{
    bowling_score game;
    int totals[10];
    bowling_score_init(&game);
    for (int i=0;i<12;i++) CHECK(bowling_score_add(&game,10));
    CHECK(game.complete && bowling_score_totals(&game,totals)==300);
    CHECK(!bowling_score_add(&game,0));
    bowling_score_init(&game);
    for (int i=0;i<21;i++) CHECK(bowling_score_add(&game,5));
    CHECK(game.complete && bowling_score_totals(&game,totals)==150);
    bowling_score_init(&game);
    for (int i=0;i<10;i++) {
        CHECK(bowling_score_add(&game,9)); CHECK(bowling_score_add(&game,0));
    }
    CHECK(game.complete && bowling_score_totals(&game,totals)==90);
    bowling_score_init(&game);
    for (int i=0;i<20;i++) CHECK(bowling_score_add(&game,0));
    CHECK(game.complete && bowling_score_totals(&game,totals)==0);
    bowling_score_init(&game);
    CHECK(bowling_score_add(&game,7));
    CHECK(!bowling_score_add(&game,4) && game.count==1 && game.remaining==3);
    CHECK(bowling_score_add(&game,3));
    CHECK(bowling_score_totals(&game,totals)==0 && totals[0]==-1);
    CHECK(bowling_score_add(&game,6));
    CHECK(bowling_score_totals(&game,totals)==16 && totals[0]==16 && totals[1]==-1);
    {
        static const uint8_t rolls[] = {10,7,3,9,0,10,0,8,8,2,0,6,10,10,10,8,1};
        bowling_score_init(&game);
        for (unsigned i=0;i<sizeof(rolls);i++) CHECK(bowling_score_add(&game,rolls[i]));
        CHECK(game.complete && bowling_score_totals(&game,totals)==167);
        CHECK(totals[0]==20 && totals[1]==39 && totals[8]==148);
    }
    // X, 7, 4 in the tenth is illegal because only three pins remain.
    bowling_score_init(&game);
    for (int i=0;i<18;i++) CHECK(bowling_score_add(&game,0));
    CHECK(bowling_score_add(&game,10)); CHECK(bowling_score_add(&game,7));
    CHECK(!bowling_score_add(&game,4));
    CHECK(bowling_score_add(&game,3));
    CHECK(game.complete && bowling_score_totals(&game,totals)==20);
    // Exhaust all legal combinations in the tenth after nine open gutter frames.
    for (unsigned first=0;first<=10;first++) {
        for (unsigned second=0;second<=(first==10 ? 10 : 10-first);second++) {
            unsigned bonus = first==10 || first+second==10;
            unsigned max_third = first==10 && second<10 ? 10-second : 10;
            for (unsigned third=0;third<=(bonus ? max_third : 0);third++) {
                bowling_score_init(&game);
                for (int i=0;i<18;i++) CHECK(bowling_score_add(&game,0));
                CHECK(bowling_score_add(&game,first));
                CHECK(bowling_score_add(&game,second));
                if (bonus) CHECK(bowling_score_add(&game,third));
                CHECK(game.complete);
                CHECK(bowling_score_totals(&game,totals)==(int)(first+second+(bonus ? third : 0)));
                CHECK(!bowling_score_add(&game,0));
            }
        }
    }
    return 0;
}
#ifndef BOWLING_NO_TEST_MAIN
int main(void) { return run_score_tests(); }
#endif
