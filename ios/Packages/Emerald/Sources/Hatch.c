#include "Edition.h"
#include "GameRead.h"
#include "DayCare.h"
#include "BagIcon.h"
#include "BagText.h"

static unsigned byte(const GameReadPort *c, unsigned p){ return c->byte(p); }
static unsigned half(const GameReadPort *c, unsigned p){ return c->half(p); }
static unsigned word(const GameReadPort *c, unsigned p){ return c->word(p); }
enum { cb=0x030022c4, summary=0x0203cf1c, sprites=0x02020630, shell=sprites+68,
       text=0x02021fc4, party=0x020244ec, count=party-3 };

// Summary has a public display copy with a separate egg flag and a
// remaining-cycle field. No species, stats, parents or moves escape here.
static bool eggInfo(const GameReadPort *c,HatchState *s) {
    unsigned p=word(c,summary), handler=word(c,0x03005e00);
    if (p<0x02000000 || p>0x0203be00 || word(c,p)!=party || word(c,p+4)!=emeraldAddress(0x081b3895) ||
        half(c,p+0x72)!=412 || byte(c,p+0x74)!=1 || byte(c,p+0x40c0) ||
        byte(c,p+0x40bc) || !byte(c,0x03005e04) ||
        (handler!=emeraldAddress(0x081c0511) && handler!=emeraldAddress(0x081c0705) && handler!=emeraldAddress(0x081c0485))) return false;
    int slot=byte(c,p+0x40be), size=byte(c,count);
    if (size<1 || size>6 || slot>=size || (byte(c,party+100*slot+19)&7)!=6) return false;
    unsigned cycles=byte(c,p+0xa0), source=byte(c,p+0x79);
    unsigned message=cycles<=5 ? emeraldAddress(0x085ea4a2) : cycles<=10 ? emeraldAddress(0x085ea475) :
                     cycles<=40 ? emeraldAddress(0x085ea442) : emeraldAddress(0x085ea40b);
    unsigned memo=source==0x20 ? emeraldAddress(0x085ea647) : source==0xfd ? emeraldAddress(0x085ea6d7) : 0;
    if (!memo || !menuText(c,message,100,s->caption,sizeof(s->caption)) ||
        !menuText(c,memo,100,s->note,sizeof(s->note))) return false;
    s->slot=slot;
    s->count=size;
    s->ready=handler==emeraldAddress(0x081c0511) && !(byte(c,0x02037fdb)&128);
    return true;
}

// NextMon changes the slot before replacing the summary copy. Keep only
// the outgoing Egg's already decoded page until the next member is ready.
bool hatchSummaryChanging(int slot) {
  const GameReadPort *c = gameReadFrame();
  if (!c || word(c, cb) != emeraldAddress(0x081bfab5) || word(c, 0x03005e00) != emeraldAddress(0x081c0705) ||
      !byte(c, 0x03005e04))
    return false;
  unsigned p = word(c, summary), size = byte(c, count);
  return p >= 0x02000000 && p <= 0x0203be00 && word(c, p) == party &&
         word(c, p + 4) == emeraldAddress(0x081b3895) && !byte(c, p + 0x40bc) &&
         !byte(c, p + 0x40c0) && size <= 6 && (unsigned)slot < size &&
         (byte(c, party + 100 * slot + 19) & 7) == 6;
}

bool hatchRead(HatchState *s) {
    const GameReadPort *c=gameReadFrame();
    if (!c || !s) return false;
    unsigned owner=word(c,cb);
    // The hatch script owns the screen before the shell sprite exists.
    // Show the still shell without reading the field's stale sprite slots.
    if ((owner == emeraldAddress(0x080717a1) ||
         (owner == emeraldAddress(0x08071a95) && word(c, 0x03005e00) == emeraldAddress(0x08199b85))) &&
        word(c, 0x03000e48) == emeraldAddress(0x08291fcd)) {
      *s = (HatchState){.phase = 1, .choice = -1, .frame = word(c, 0x030022e0)};
      return true;
    }
    if (owner!=emeraldAddress(0x081bfab5) && owner!=emeraldAddress(0x08071a95)) return false;
    *s=(HatchState){.choice=-1,.frame=word(c,0x030022e0)};
    if (owner==emeraldAddress(0x081bfab5)) return eggInfo(c,s);
    if (word(c,0x02020004)!=0x1a0f0200 || word(c,shell+8)!=emeraldAddress(0x0832bfd4) ||
        !(byte(c,shell+62)&1) || !(byte(c,sprites+62)&1)) return false;
    unsigned phase=word(c,shell+28);
    switch(emeraldKey(phase)) {
        case 0x08007429: s->phase=(byte(c,shell+62)&4) ? 8:1; break;
        case 0x08071e35: s->phase=2; break;
        case 0x08071e8d: s->phase=3; break;
        case 0x08071ef1: s->phase=4; break;
        case 0x08071fa5: s->phase=5; break;
        case 0x08071fc9: s->phase=6; break;
        case 0x08072049: s->phase=7; break;
        default: return false;
    }
    s->tick=half(c,shell+46);
    s->drift=(int16_t)half(c,shell+36);
    s->spring=(int16_t)half(c,sprites+38);
    s->pose=half(c,sprites+42);
    if (s->phase!=8) return true;
    // Skip stale field printer data (the previous "Huh?" message).
    char name[32];
    if (!menuText(c,0x02021cc4,11,name,sizeof(name)) ||
        !menuText(c,text,100,s->caption,sizeof(s->caption)) || !strstr(s->caption,name)) {
        s->caption[0]=0;
        return true;
    }
    if (word(c,0x02020010)==0x05091500 && byte(c,0x02020014)==4 &&
        !byte(c,0x020201cb) && byte(c,0x0203cd91)==1) {
        s->choice=byte(c,0x0203cd92);
        if (s->choice>1) return false;
        s->ready=!(byte(c,0x02037fdb)&128);
    }
    return true;
}

bool hatchPortrait(uint32_t pixels[4096]) {
    const GameReadPort *c=gameReadFrame();
    HatchState s;
    if (!pixels || !hatchRead(&s) || s.phase<7 || (byte(c,sprites+62)&5)!=1 ||
        !menuPortrait(c,sprites,3,pixels)) return false;
    for (int i=0;i<4096;i++) if (pixels[i]) return true;
    return false;
}
