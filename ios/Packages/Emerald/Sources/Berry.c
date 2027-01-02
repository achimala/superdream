#include "Edition.h"
#include "GameRead.h"
#include "Berry.h"
#include "BerryCaseReader.h"
#include "BagIcon.h"
#include "BagText.h"
#include <stdio.h>

static unsigned byte(const GameReadPort *c, unsigned p) { return c->byte(p); }
static unsigned half(const GameReadPort *c, unsigned p) { return c->half(p); }
static unsigned word(const GameReadPort *c, unsigned p) { return c->word(p); }
static bool ram(unsigned p, unsigned size) {
    return p >= 0x02000000 && p <= 0x02040000-size && !(p&3);
}

enum {
    callback=0x030022c4, field=0x08085e5d, tag=0x08177c55, task=0x03005e00,
    choose=0x08178655, turn=0x081787ad, closeTag=0x08178611, bag=0x0203ce54,
    windows=0x02020004, sprites=0x02020630, inventory=0x02039df0, berries=0x0858a670,
    script=0x03000e40, lastTalked=0x020375f2
};

static bool entryText(const GameReadPort *c, unsigned p, char *text) {
    return p>=0x08000000 && p<=0x08ffff80 && menuText(c,p,128,text,128);
}

bool berryRead(BerryState *out) {
    const GameReadPort *c = gameReadFrame();
    if (!out || !c || word(c, callback)!=emeraldAddress(tag) || !byte(c, task+4) ||
        byte(c, bag+9)!=3 || word(c, windows)!=0x08040b01 ||
        word(c, windows+24)!=0x190e0401) return false;
    *out=(BerryState){0};
    unsigned fn = word(c,task);
    if (fn == emeraldAddress(turn) || fn == emeraldAddress(closeTag)) {
        out->moving = true;
        return true;
    }
    if (fn != emeraldAddress(choose)) return false;
    // gSpecialVar_ItemId still points at the first tag after paging.
    // The two current Berries list offsets track the actual displayed card.
    unsigned list = word(c, inventory);
    if (!ram(list,46*4) || byte(c, inventory+4)!=46) return false;
    unsigned cursor = half(c,bag+18), first = half(c,bag+28);
    while (out->count<46 && half(c,list+4*out->count)) out->count++;
    out->index = first+cursor;
    if (cursor>7 || out->index>=out->count || out->count>43) return false;
    int id = (int)half(c,list+4*out->index)-132;
    if (id<1 || id>43) return false;
    unsigned data = emeraldAddress(berries)+(id-1)*28;
    static const unsigned firmness[] = {
        0,0x085e923a,0x085e9244,0x085e9249,0x085e924e,0x085e9258
    };
    unsigned feel = byte(c,data+7);
    if (feel>5 || !menuText(c,data,7,out->name,sizeof(out->name)) ||
        !entryText(c,word(c,data+12),out->first) ||
        !entryText(c,word(c,data+16),out->second)) return false;
    if (feel) {
        if (!menuText(c,emeraldAddress(firmness[feel]),16,out->firmness,sizeof(out->firmness))) return false;
        // Reverse turns overwrite the shared text buffer with the header.
        // Convert the stored millimeters to the nearest tenth of an inch.
        unsigned tenths=(half(c,data+8)*100+127)/254;
        snprintf(out->size,sizeof(out->size),"%u.%u”",tenths/10,tenths%10);
    } else {
        strcpy(out->firmness,"???");
        strcpy(out->size,"???");
    }
    out->id=id;
    out->maximum=byte(c,data+10);
    out->minimum=byte(c,data+11);
    out->hours=byte(c,data+20);
    out->spicy=byte(c,data+21);
    out->dry=byte(c,data+22);
    out->sweet=byte(c,data+23);
    out->bitter=byte(c,data+24);
    out->sour=byte(c,data+25);
    out->smoothness=byte(c,data+26);
    out->ready=!(byte(c,0x02037fdb)&128) && !half(c,0x030022ec);
    return true;
}

bool berryIcon(uint32_t pixels[4096]) {
    const GameReadPort *c=gameReadFrame();
    // The berry is the only square 64px sprite using this image table.
    if (!c || !pixels || word(c,callback)!=emeraldAddress(tag) || word(c,task)!=emeraldAddress(choose) ||
        word(c,sprites+12)!=emeraldAddress(0x0857fbe4) || (byte(c,sprites+62)&5)!=1 ||
        !menuPortrait(c,sprites,3,pixels)) return false;
    for (int i=0;i<4096;i++) if (pixels[i]) return true;
    return false;
}

bool berryPlotRead(BerryPlot *out) {
    const GameReadPort *c = gameReadFrame();
    if (!out || !c || word(c,callback)!=emeraldAddress(field) || !byte(c,0x03000f2c)) return false;
    unsigned id=half(c,lastTalked), save=word(c,0x03005d8c), events=word(c,0x0203731c);
    if (!id || id>64 || !ram(save,0x1a9c) || events<0x08000000 || events>0x08ffffe0 ||
        byte(c,events)>64) return false;
    // Berry scripts call shared message and yes/no routines. Only use
    // the last-talked index while a plot actually owns the active script.
    unsigned depth=byte(c,script);
    if (depth>3) return false;
    bool planting=false;
    for (unsigned n=0;n<=depth;n++) {
        unsigned pc=word(c,script+8+4*n);
        if (pc>=emeraldAddress(0x08274320) && pc<emeraldAddress(0x082745a0)) planting=true;
    }
    if (!planting) return false;
    for (unsigned i=0;i<byte(c,events);i++) {
        unsigned object=save+0xc70+24*i;
        if (byte(c,object)!=id || byte(c,object+1)!=60) continue;
        unsigned slot=half(c,object+14);
        if (slot>=128) return false;
        unsigned tree=save+0x169c+slot*8;
        unsigned stage=byte(c,tree+1)&127, kind=byte(c,tree);
        if (stage>5 || kind>43 || (!stage != !kind)) return false;
        *out=(BerryPlot){.id=kind,.stage=stage,.minutes=half(c,tree+2),.fruit=byte(c,tree+4)};
        if (!stage) return true;
        unsigned record=emeraldAddress(berries)+(kind-1)*28;
        out->duration=byte(c,record+20)*60;
        out->watered=stage<5 && (byte(c,tree+5)&(1<<(stage+3)));
        return menuText(c,record,7,out->name,sizeof(out->name));
    }
    return false;
}

bool berryCaseRead(BerryCaseState *out, BerryCaseBlock blocks[40]) {
  const GameReadPort *c = gameReadFrame();
  unsigned control = task + 40;
  if (!c || !out || !blocks)
    return false;
  unsigned cb = word(c, callback);
  if (cb != emeraldAddress(0x0813591d))
    return safariCaseTransfer(c, cb, out, blocks);
  if (!byte(c, control + 4) || word(c, windows) != 0x09010200)
    return false;
  unsigned handler = word(c, control);
  *out = (BerryCaseState){.action = -1, .source = -1};
  unsigned box = word(c, 0x0203ab50);
  if (!caseOwner(c, box, out))
    return false;
  if (handler == emeraldAddress(0x08136525)) {
    out->closing = true;
    return true;
  }
  unsigned id = half(c, control + 8);
  if (id >= 16)
    return false;
  unsigned list = task + 40 * id, save = word(c, 0x03005d8c);
  if (!ram(save, 0x988) || !byte(c, list + 4) || word(c, list) != emeraldAddress(0x081ae459) ||
      word(c, list + 12) != emeraldAddress(0x08135f71))
    return false;
  int count = half(c, list + 20) - 1;
  unsigned entries = word(c, list + 8),
           cursor = half(c, list + 32) + half(c, list + 34);
  if (count < 0 || count > 40 || cursor > (unsigned)count ||
      entries != box + 0x80c || byte(c, box + 0x80a) != count + 1 ||
      word(c, entries + 8 * count + 4) != 0xfffffffe)
    return false;
  out->cursor = cursor;
  out->count = count;
  switch (emeraldKey(handler)) {
  case 0x081365c9:
    break;
  case 0x0813671d:
    out->moving = true;
    out->source = half(c, control + 12);
    if (out->source >= count)
      return false;
    break;
  case 0x081369e1:
    out->action = byte(c, 0x0203cd92);
    if (out->action >= out->options || out->cursor >= count ||
        !caseCommands(c, box, out))
      return false;
    break;
  case 0x08121fdd:
  case 0x08121f3d:
    if (out->mode != 0 || out->cursor >= count ||
        !menuText(c, 0x02021fc4, 96, out->message, 128))
      return false;
    if (handler == emeraldAddress(0x08121fdd)) {
      out->action = byte(c, 0x0203cd92);
      if (out->action > 1)
        return false;
    }
    break;
  default:
    return false;
  }
  for (int i = 0; i < count; i++) {
    unsigned p = save + 0x848 + 8 * i;
    if (word(c, entries + 8 * i + 4) != (unsigned)i ||
        !caseBlock(c, p, &blocks[i]))
      return false;
  }
  out->ready = !(byte(c, 0x02037fdb) & 128) && !half(c, 0x030022ec);
  return true;
}
