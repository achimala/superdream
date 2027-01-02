#include "Edition.h"
#include <string.h>
#include "GameRead.h"
#include "GameCorner.h"
#include "BagText.h"

static unsigned byte(const GameReadPort *c,unsigned p){return c->byte(p);}
static unsigned half(const GameReadPort *c,unsigned p){return c->half(p);}
static unsigned word(const GameReadPort *c,unsigned p){return c->word(p);}
enum { cb=0x030022c4, tasks=0x03005e00, script=0x03000e48, picker=0x0203cd92,
       message=0x02021fc4, windows=0x02020004, printer=0x020201b0 };

static unsigned active(const GameReadPort *c,unsigned fn){
    for(unsigned p=tasks;p<tasks+40*16;p+=40)
        if (byte(c,p+4) && word(c,p)==fn) return p;
    return 0;
}
static bool ram(unsigned p,unsigned size) {
    return p>=0x02000000 && p<=0x02040000-size && !(p&3);
}
bool cornerCounter(CounterState *out) {
    const GameReadPort *c=gameReadFrame();
    if (!out || !c || word(c,cb)!=emeraldAddress(0x08085e5d) || !byte(c,0x03000f2c) ||
        word(c,windows)!=0x1b0f0200) return false;
    unsigned save=word(c,0x03005d8c),trainer=word(c,0x03005d90);
    if (!ram(save,0x498) || !ram(trainer,0xb0) || half(c,save+4)!=0x030a) return false;
    unsigned cash=word(c,windows+12);
    if (cash!=0x0a010100 && cash!=emeraldAddress(0x08010100)) return false;
    unsigned pc=word(c,script),caller=word(c,script+4);
    unsigned mask=word(c,trainer+0xac),money=word(c,save+0x490)^mask;
    unsigned coins=half(c,save+0x494)^(mask&0xffff);
    if (money>999999 || coins>9999) return false;
    *out=(CounterState){.money=money,.coins=coins,.ready=!(byte(c,0x02037fdb)&128)};
    if (active(c,emeraldAddress(0x080e2059))) {
        // The wallet overwrites the last message buffer while the prize
        // list is open. Identify exactly the three active menu scripts.
        switch (emeraldKey(pc)) {
            case 0x0820fbeb: out->mode=CornerCoins; out->count=3; break;
            case 0x0820fd30: out->mode=CornerDolls; out->count=4; break;
            case 0x0820fede: out->mode=CornerTMs; out->count=6; break;
            default: return false;
        }
        out->cursor=byte(c,picker);
        return out->cursor<out->count && byte(c,picker+2)==(unsigned)out->count-1;
    }
    out->wager=pc==emeraldAddress(0x082a5b11);
    if (!out->wager && (byte(c,script-8)!=1 || caller<emeraldAddress(0x0820fbc3) || caller>=emeraldAddress(0x08210140)))
        return false;
    // The roulette attendant waits for A/B without opening a yes/no window.
    if (out->wager && cash == emeraldAddress(0x08010100) && active(c, emeraldAddress(0x081429a1))) {
      out->mode = CornerNotice;
      out->count = 1;
      return menuText(c, message, 180, out->message, sizeof(out->message));
    }
    unsigned task=active(c,out->wager ? emeraldAddress(0x08121fdd):emeraldAddress(0x080e215d));
    if (task) {
        if ((!out->wager && pc!=emeraldAddress(0x0827133b)) || byte(c,picker)>1 ||
            word(c,windows+24)!=0x05091500) return false;
        out->mode=CornerConfirm;
        out->count=2;
        out->cursor=byte(c,picker);
        out->ready=out->ready && (out->wager || half(c,task+12)>=5);
    } else {
        unsigned end=word(c,printer);
        if (out->wager || (pc!=emeraldAddress(0x08271330) && pc!=emeraldAddress(0x08271331) && pc!=emeraldAddress(0x0827133b)) ||
            end<message || end>message+200 || half(c,printer+4)!=0x0100) return false;
        out->mode=CornerNotice;
        out->count=1;
        // The prize clerk scrolls the last line of a declined exchange.
        // Keep both cartridge advances. Never send A on the player's behalf.
        for(unsigned i=0;i<180 && byte(c,message+i)!=255;i++) {
            if(byte(c,message+i)!=0xfa) continue;
            if(end<=message+i+1) {
                out->ready=out->ready && byte(c,printer+28)==3 && end==message+i+1;
                return menuTextUntil(c,message,180,out->message,sizeof(out->message),0xfa);
            }
            unsigned line=i;
            while(line>0 && byte(c,message+line-1)!=0xfe)line--;
            out->ready=out->ready && !byte(c,printer+27) && pc==emeraldAddress(0x08271331);
            if(!menuTextUntil(c,message+line,180-line,out->message,128,0xfa))return false;
            size_t used=strlen(out->message);
            out->message[used++]=' ';
            return menuText(c,message+i+1,179-i,out->message+used,sizeof(out->message)-used);
        }
        out->ready=out->ready && !byte(c,printer+27) && pc==emeraldAddress(0x08271331);
    }
    return menuText(c,message,180,out->message,sizeof(out->message));
}

#include "BagIcon.h"
enum { reelScreen=0x0812a671, reelData=0x0203ab34, sprites=0x02020630 };

bool cornerReels(ReelsState *s,int16_t marks[30]) {
    const GameReadPort *c=gameReadFrame();
    if (!s || !marks || !c || word(c,cb)!=emeraldAddress(reelScreen) || !byte(c,tasks+5*40+4) ||
        word(c,tasks+5*40)!=emeraldAddress(0x0812aac9)) return false;
    unsigned p=word(c,reelData);
    if (!ram(p,64)) return false;
    int phase=byte(c,p);
    if(phase<2 || phase>28)return false;
    *s=(ReelsState){.phase=phase,.credit=half(c,p+12),.payout=half(c,p+14),
        .energy=byte(c,p+2),.turns=byte(c,p+10),.pose=-1,
        .bet=half(c,p+18),.reel=half(c,p+24),.choice=-1,.ready=!(byte(c,0x02037fdb)&128)};
    if(s->credit>9999 || s->payout>9999 || s->bet>3 || s->reel>3 ||
       s->energy>16 || s->turns>5)return false;
    if(phase==22) {
        if(word(c,windows+12)!=0x05081600 || byte(c,picker)>1)return false;
        s->choice=byte(c,picker);
    }
    if(phase==8) {
        unsigned info=active(c,emeraldAddress(0x0812dcd5));
        s->ready=s->ready && info && half(c,info+8)==6;
    }
    // START collects the entire payout only once the win fanfare finishes.
    if (phase == 15) {
      s->replay = (half(c, p + 8) & 4) != 0; // free spin branch at 0812b0aa
      unsigned pay = active(c, emeraldAddress(0x0812bafd));
      s->ready = s->ready && pay && half(c, pay + 8) == 1 && s->payout > 0 &&
                 !active(c, emeraldAddress(0x080a3141));
      // 0812cf34 arms the five line sprites. Their callback 0812d024
      // blends data[3] while data[1] is set, even on a zero-coin replay.
      if (!ram(p, 0x49))
        return false;
      for (unsigned i = 0; i < 5; i++) {
        unsigned id = byte(c, p + 0x44 + i), obj = sprites + 68 * id;
        if (id >= 64 || !(byte(c, obj + 62) & 1) ||
            word(c, obj + 28) != emeraldAddress(0x0812d025) || half(c, obj + 46) != i ||
            half(c, obj + 48) != 1)
          continue;
        unsigned light = half(c, obj + 54);
        if (light <= 8)
          s->lamps[i] = 1 + light;
      }
    }
    if(phase==10) {
        unsigned task=active(c,emeraldAddress(0x0812d4ed));
        // The bonus task retires one tick before the main reels resume.
        if(!task && word(c,tasks+240)==emeraldAddress(0x0812d4ed) &&
           (half(c,tasks+248)==13 || half(c,tasks+248)==18)) task=tasks+240;
        if(!task || half(c,task+8)>18 || half(c,p+22)>6)return false;
        s->stage=half(c,task+8);
        // Display the machine's moving counter, never the outcome before
        // its reveal. The mascot streams frames into one 64x64 OBJ.
        // 0812bce8 reads the strip one position ahead at the center.
        s->dial = byte(c, emeraldAddress(0x085a76ad) + (half(c, p + 22) + 1) % 6);
        if (s->dial > 5)
          return false;
        unsigned mascot=sprites+31*68;
        if(word(c,mascot+28)==emeraldAddress(0x0812e425) && byte(c,mascot+42)<=5 && byte(c,mascot+43)<4)
            s->pose=4*byte(c,mascot+42)+byte(c,mascot+43);
    }
    for (int i=0;i<15;i++) {
        unsigned obj=sprites+68*i;
        int tile=half(c,obj+4)&1023;
        if(!(byte(c,obj+62)&1) || word(c,obj+28)!=emeraldAddress(0x0812e155) ||
            half(c,obj+46)!=(unsigned)(i/5) || tile<64 || tile>160 || tile%16)return false;
        marks[2*i]=tile/16-4;
        marks[2*i+1]=(int16_t)half(c,obj+34)+(int16_t)half(c,obj+38);
    }
    return true;
}

bool reelSymbol(int index,uint32_t pixels[1024]) {
    const GameReadPort *c=gameReadFrame();
    if(!c || !pixels || index<0 || index>=7 || word(c,cb)!=emeraldAddress(reelScreen))return false;
    // The Info sheet needs all seven symbols, including the ones beyond the
    // visible reels. They occupy consecutive runs of 16 tiles in OBJ VRAM.
    return word(c,sprites+28)==emeraldAddress(0x0812e155) &&
        menuTiles(c,(half(c,sprites+4)&0xf000)+64+16*index,2,pixels);
}

bool reelMascot(uint32_t pixels[4096]) {
    const GameReadPort *c=gameReadFrame();
    unsigned obj=sprites+31*68;
    return c && pixels && word(c,cb)==emeraldAddress(reelScreen) && word(c,obj+28)==emeraldAddress(0x0812e425) &&
        menuPortrait(c,obj,3,pixels);
}

enum { wheelScreen=0x08140239, wheelData=0x0203ab88 };

bool wheelSymbol(int index,uint32_t pixels[256]) {
    const GameReadPort *c=gameReadFrame();
    if (!c || !pixels || index<0 || index>=4 || word(c,cb)!=emeraldAddress(wheelScreen)) return false;
    unsigned obj=sprites+68*(17+index);
    return word(c,obj+28)==emeraldAddress(0x0814390d) && menuPortrait(c,obj,1,pixels);
}

bool wheelGuest(uint32_t pixels[1024]) {
    const GameReadPort *c=gameReadFrame();
    unsigned obj=sprites+68*54;
    return c && pixels && word(c,cb)==emeraldAddress(wheelScreen) && (byte(c,obj+62)&5)==1 &&
        menuIcon(c,obj,pixels);
}

static void rescueBall(const GameReadPort *c,WheelState *s) {
    // A ball that lands on an occupied pocket can summon a flying or
    // jumping guest. Unlike the ball, these sprites move their base origin.
    unsigned obj=sprites+68*54;
    unsigned tile=half(c,obj+4)&1023;
    switch(emeraldKey(word(c,obj+28))) {
        case 0x08144c71: case 0x08144d95:
            if(tile<16 || tile>64) return;
            break;
        case 0x08144fb1: case 0x08145031: case 0x081450d9: case 0x08145295:
            if(tile!=96 && tile!=112) return;
            break;
        default: return;
    }
    if((byte(c,obj+62)&5)!=1 || tile%16)return;
    s->guest=tile/16;
    s->guestX=(int16_t)half(c,obj+32)+(int16_t)half(c,obj+36)-116;
    s->guestY=(int16_t)half(c,obj+34)+(int16_t)half(c,obj+38)-80;
    s->flipped=(half(c,obj+2)&0x1000)!=0;
    unsigned shadow=obj+(tile<=64 ? 136:68);
    if ((byte(c,shadow+62)&5)==1 && (half(c,shadow+4)&1023)==132) {
        s->shadow=true;
        s->shadowX=(int16_t)half(c,shadow+32)+(int16_t)half(c,shadow+36)-116;
        s->shadowY=(int16_t)half(c,shadow+34)+(int16_t)half(c,shadow+38)-80;
    }
}

bool cornerWheel(WheelState *s,int16_t positions[36]) {
    const GameReadPort *c=gameReadFrame();
    if (!s || !c || !positions || word(c,cb)!=emeraldAddress(wheelScreen) || !byte(c,tasks+4) ||
        !byte(c,tasks+44) || word(c,tasks+40)!=emeraldAddress(0x08140815)) return false;
    unsigned p=word(c,wheelData);
    if (!ram(p,184)) return false;
    *s=(WheelState){.credit=half(c,tasks+34),.cell=half(c,tasks+16),
        .wager=byte(c,p+25),.balls=half(c,tasks+20),.occupied=word(c,p+8),
        .choice=-1,.multiplier=half(c,tasks+12),.landed=half(c,tasks+32),
        .ready=!(byte(c,0x02037fdb)&128)};
    if (s->credit>9999 || s->wager<1 || s->wager>6 || s->balls>6 ||
        s->cell>19 || s->landed>19 || s->multiplier>12 || (s->occupied>>20)) return false;
    unsigned task = word(c, tasks);
    switch (emeraldKey(task)) {
    case 0x08141041:
    case 0x08140fc5: {
      // The odds counter is a sprite. It changes as cells fill, even
      // when the cursor is over an entire row or column.
      unsigned obj = sprites + 12 * 68, index = byte(c, obj + 43);
      if (!s->cell || index > 4 || word(c, obj + 28) != emeraldAddress(0x0814390d))
        return false;
      s->multiplier = (int[]){0, 3, 4, 6, 12}[index];
      // The accept frame still has the previous bet in task data.
      s->phase = task == emeraldAddress(0x08141041) ? WheelBet : WheelSpin;
      break;
    }
    case 0x08140f6d:
    case 0x081410fd:
    case 0x08141345:
    case 0x0814155d:
    case 0x081415d5:
      s->phase = WheelSpin;
      break;
    case 0x081416d5:
    case 0x08141779:
    case 0x0814189d:
    case 0x08141801:
      s->phase = WheelLand;
      break;
    case 0x08141ef9:
      // A single shared delay task handles the introduction, a brief
      // pause after landing, the result and the six-ball board clear.
      switch (emeraldKey(word(c, p + 0xac))) {
      case 0x08140969:
        s->phase = WheelGuide;
        break;
      case 0x0814189d:
        s->phase = WheelLand;
        break;
      case 0x08141a19:
        s->phase = WheelHit;
        break;
      case 0x08141ac1:
        s->phase = half(c, tasks + 18) ? WheelPay : WheelMiss;
        break;
      case 0x08140995:
        // Out of credit. The delay task accepts A/B or times out.
        if (s->credit >= s->wager ||
            !menuText(c, word(c, emeraldAddress(0x08141d04)), 64, s->notice, sizeof(s->notice)))
          return false;
        s->phase = WheelEmpty;
        break;
      case 0x08141d0d:
        s->phase = WheelReset;
        break;
      default:
        return false;
      }
      s->ready = s->ready && half(c, p + 0xaa) == 3;
      break;
    case 0x08121fdd:
      if (word(c, windows + 12) != 0x05091500 || byte(c, picker) > 1)
        return false;
      s->choice = byte(c, picker);
      s->phase = WheelReplay;
      break;
    case 0x08140995:
    case 0x08140915:
    case 0x08140969:
    case 0x08140bd1:
    case 0x08140b8d:
    case 0x08141985:
    case 0x08141a19:
    case 0x08141ac1:
    case 0x08141b59:
    case 0x08141d0d:
    case 0x08141e7d:
      s->phase = WheelShift;
      break;
    default:
      return false;
    }
    // The wheel and ball sprites share the same origin. Follow their actual
    // offsets, including rebounds and the final snap into each pocket.
    for (int i=0;i<18;i++) {
        unsigned obj=sprites+68*(i<12 ? i+42 : i-12);
        if (i<12 && word(c,obj+28)!=emeraldAddress(0x08143281)) return false;
        if ((byte(c,obj+62)&5)==1) s->visible|=1u<<i;
        positions[2*i]=(int16_t)half(c,obj+36);
        positions[2*i+1]=(int16_t)half(c,obj+38);
    }
    s->turn = (float)(int16_t)half(c, p + 0x24) - 75;
    uint32_t roll[2] = {word(c, p + 0x88), word(c, p + 0x94)};
    float value[2];
    memcpy(value, roll, sizeof value);
    if (value[0] >= -720 && value[0] <= 720 && value[1] >= 0 &&
        value[1] <= 90) {
      s->angle = value[0];
      s->distance = value[1];
    }
    if (s->phase==WheelSpin) rescueBall(c,s);
    return true;
}

bool lotteryDesk(TicketState *s) {
    const GameReadPort *c=gameReadFrame();
    if (!s || !c || word(c,cb)!=emeraldAddress(0x08085e5d) || !byte(c,0x03000f2c)) return false;
    unsigned save=word(c,0x03005d8c);
    if (!ram(save,8) || half(c,save+4)!=0x100d) return false;
    // Two identical clerks share the counter. Only one runs the lottery.
    unsigned pc=word(c,script), caller=word(c,script+4), depth=byte(c,script-8);
    if (!depth && (pc<emeraldAddress(0x0821f69c) || pc>emeraldAddress(0x0821f82e))) return false;
    if (depth && (caller<emeraldAddress(0x0821f69c) || caller>emeraldAddress(0x0821f82e))) return false;
    *s=(TicketState){.number=-1,.matching=-1};
    if (!depth) {
        s->picking=pc==emeraldAddress(0x0821f6cf);
        s->checking=pc>=emeraldAddress(0x0821f6ec) && pc<=emeraldAddress(0x0821f708);
        s->dormant=true;
        if (s->checking) s->number=half(c,0x020375e8);
        return true;
    }
    if (caller==emeraldAddress(0x0821f6e2)) {
        // Never reveal the number in advance. The field printer must first
        // pass all five digits, including any leading zeros.
        unsigned end=word(c,printer);
        if (end>=message+31 && end<=message+160 && byte(c,message+32)==0xfb)
            s->number=half(c,0x020375e8);
    } else if ((caller>=emeraldAddress(0x0821f720) && caller<=emeraldAddress(0x0821f767)) ||
               caller==emeraldAddress(0x0821f7a9) || caller==emeraldAddress(0x0821f7b7)) {
        // Rank, reward and ticket are script outputs. The game checks the
        // party AND stored creatures, so don't compare with the trainer ID.
        unsigned rank=half(c,0x020375e0);
        if (rank>4) return false;
        s->number=half(c,0x020375e8);
        s->matching=rank ? (int)rank+1 : 0;
        if (rank) s->prize=half(c,0x020375e2);
    }
    return true;
}
