#ifndef EMERALD_HALL_OF_FAME_H
#define EMERALD_HALL_OF_FAME_H
#include <stdbool.h>
#include <stdint.h>
enum { HallRegister = 1, HallGather, HallSaving, HallSummon, HallMember,
       HallTeam, HallTrainer, HallCongrats, HallLeave };
typedef struct {
    uint32_t frame;
    int phase, count, index, loaded, elapsed, fade;
    int hours, minutes;
    bool ready;
} HallSignal;
typedef struct {
    uint32_t personality, trainer;
    int species, number, level, gender;
    char nick[32], name[32];
} HallRecord;
typedef struct {
    char trainer[32], title[32], welcome[64], saving[32], power[64], champion[32], congrats[32];
    char number[16], level[16], name[16], time[16], identifier[16];
    int id;
    bool female;
} HallLabels;
bool hallRead(HallSignal *out);
bool hallLabels(HallLabels *out);
bool hallRecords(HallRecord out[6]);
typedef struct {
  uint32_t party[6];
  int count, fade, stage;
  bool loading;
} HallGateSignal;
bool hallEntrance(HallGateSignal *out);
// BPEE assembles its final wordmark from ten reusable letter tiles.
typedef struct {
  uint32_t frame, party[6];
  int count, fade;
  int loading;
  bool title, ready, leaving;
  uint8_t ink[40 * 24]; // 192 × 40 wordmark, low bit first per row
} HallEnding;
bool hallEnding(HallEnding *out);
typedef struct {
    int slide, x, scale, opacity;
} CreditPortrait;
typedef struct {
    uint32_t frame;
    int page, ink, fade, scene, player, rival, shown;
    bool female, cycling, loading;
    CreditPortrait portraits[3];
} CreditSignal;
typedef struct {
    char text[80];
    bool heading;
} CreditLine;
enum { CreditSlides = 71, CreditLines = 5 };
bool creditsRead(CreditSignal *out);
bool creditsPage(int page, CreditLine lines[CreditLines]);
bool creditsRoll(int32_t species[CreditSlides]);
#endif
