#include "Edition.h"
#include "MailPreview.h"
#include "BagText.h"

// BPEE rev 0, field Bag -> CHECK. The blank viewer's Mail pointer
// points into temporary stack space. Use the Bag's selected item and
// the viewer's own layout, never treat that pointer as saved mail.
bool mailPreviewRead(MailPreviewState *out) {
  const GameReadPort *c = gameReadFrame();
  if (!c || !out)
    return false;
  unsigned cb = c->word(0x030022c4);
  if (cb != emeraldAddress(0x081219f1) && cb != emeraldAddress(0x08121c65))
    return false;

  unsigned p = c->word(0x0203a134), bag = 0x0203ce54;
  if ((p & 3) || p < 0x02000000 || p > 0x02040000 - 0x22c ||
      c->word(p + 0x20c) != emeraldAddress(0x081ad40d) || c->byte(p + 0x218) ||
      c->word(bag + 4) != emeraldAddress(0x08086195) || c->half(bag + 8))
    return false;

  unsigned id = c->half(bag + 40), style = c->byte(p + 0x21a);
  unsigned layout = c->word(p + 0x228);
  if (style >= 12 || id != 121 + style || layout != emeraldAddress(0x0859f458) + 12 * style)
    return false;
  unsigned item = emeraldAddress(0x085839a0) + 44 * id, detail = c->word(item + 20);
  if (c->half(item + 14) != id || c->word(item + 28) != emeraldAddress(0x080fd279) ||
      detail < 0x08000000 || detail > 0x08ffff80)
    return false;

  unsigned step = c->word(p + 0x210);
  if (cb == emeraldAddress(0x08121c65) && step != emeraldAddress(0x08121c99) && step != emeraldAddress(0x08121cc1) &&
      step != emeraldAddress(0x08121d01))
    return false;
  *out = (MailPreviewState){.style = style,
                            .lines = c->byte(layout),
                            .ready = cb == emeraldAddress(0x08121c65) && step == emeraldAddress(0x08121cc1) &&
                                     !(c->byte(0x02037fdb) & 128) &&
                                     !c->half(0x030022ec)};
  return out->lines && out->lines <= 8 &&
         menuText(c, item, 14, out->title, sizeof(out->title)) &&
         menuText(c, detail, 128, out->detail, sizeof(out->detail));
}
