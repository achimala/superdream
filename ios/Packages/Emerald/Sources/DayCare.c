#include "Edition.h"
#include "GameRead.h"
#include "DayCare.h"
#include "PartyName.h"
#include "BagText.h"

static unsigned byte(const GameReadPort *c, unsigned p){ return c->byte(p); }
static unsigned half(const GameReadPort *c, unsigned p){ return c->half(p); }
static unsigned word(const GameReadPort *c, unsigned p){ return c->word(p); }

// Emerald draws each row itself. Read the displayed level, including
// levels earned while walking. Do not calculate growth from stored XP.
static int ink(const GameReadPort *c, unsigned window, int x, int y) {
    unsigned tile=window+32*(14*(y/8)+x/8);
    return ((byte(c,tile+4*(y%8)+(x%8)/2) >> ((x&1)*4))&15)==2;
}
static unsigned signature(const GameReadPort *c, unsigned window, int x, int y) {
    unsigned result=0;
    for (int j=y;j<13;j++) {
        result*=10;
        for (int i=x;i<x+5;i++) result+=ink(c,window,i,j);
    }
    return result;
}
static int digit(const GameReadPort *c,unsigned window,int x) {
    static const unsigned strokes[]={
        322222223,211111113,321111115,321121123,222222511,
        511141114,321142223,511111111,322232223,322241123
    };
    unsigned shape=signature(c,window,x,4);
    for(int n=0;n<10;n++) if(strokes[n]==shape) return n;
    return shape==2221 ? -1 : -2; // v in the Lv prefix, or unknown
}

static bool guest(const GameReadPort *c,unsigned mon,unsigned window,DayCareGuest *guest) {
    if (!(byte(c,mon+19)&2) || !readPartyName(c,mon+8,10,guest->name)) return false;
    int units=digit(c,window,106), tens=digit(c,window,100);
    if(units<0 || tens < -1) return false;
    if(tens==0) {
        if(units!=0 || digit(c,window,94)!=1) return false;
        guest->level=100;
    } else {
        guest->level=units+(tens>0 ? 10*tens:0);
    }
    // Gender symbols follow names of variable width.
    for (int x=82;x>=15;x--) {
        bool filled=false;
        for(int y=3;y<13;y++) filled |= ink(c,window,x,y);
        if (!filled) continue;
        unsigned shape=signature(c,window,x-4,3);
        guest->gender=shape==3222315111u ? 2 : shape==1331132223u ? 1 : 0;
        break;
    }
    guest->steps=word(c,mon+136);
    return guest->level>0;
}

bool dayCareRead(DayCareState *s) {
    const GameReadPort *c=gameReadFrame();
    if (!s || !c || word(c,0x030022c4)!=emeraldAddress(0x08085e5d) ||
        !byte(c,0x03000f2c) || word(c,0x02020010)!=0x0e010f00 ||
        byte(c,0x02020014)!=6) return false;
    unsigned save=word(c,0x03005d8c), window=word(c,0x02020018);
    if (save<0x02000000 || save>0x0203c000 || half(c,save+4)!=0x16 ||
        window<0x02000000 || window>0x0203f580) return false;
    for (unsigned t=0x03005e00;t<0x03006080;t+=40) {
        if (!byte(c,t+4) || word(c,t)!=emeraldAddress(0x08071205) || half(c,t+8)>=16) continue;
        unsigned list=0x03005e00+40*half(c,t+8);
        if (!byte(c,list+4) || word(c,list)!=emeraldAddress(0x081ae459) ||
            word(c,list+8)!=emeraldAddress(0x0832b6c8) || word(c,list+16)!=emeraldAddress(0x080711b9) ||
            half(c,list+20)!=3 || half(c,list+32) || half(c,list+34)>2) return false;
        *s=(DayCareState){.cursor=half(c,list+34),.ready=!(byte(c,0x02037fdb)&128)};
        return guest(c,save+0x3030,window,&s->first) &&
               guest(c,save+0x30bc,window+14*32*2,&s->second) &&
               menuText(c,0x02021fc4,100,s->prompt,128);
    }
    return false;
}
