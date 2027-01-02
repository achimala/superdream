#include "Edition.h"
#pragma once

#include "BagText.h"
#include <stdio.h>

// A regular money window, but this script reuses the digits buffer to
// print the selected item name. Read the live total from the two save
// blocks for both the purchase and the following receipt. Never claim
// another wallet, another shop, or an arbitrary extra window.
static int vendingBalance(void) {
  unsigned save = saveBlock();
  if (save < 0x02000000 || save > 0x02040000 - 0x494 || (save & 3) ||
      half(save + 4) != 0x150d)
    return -1;
  unsigned pc = word(0x03000e48), caller = word(0x03000e4c);
  bool receipt = (pc == emeraldAddress(0x08271330) || pc == emeraldAddress(0x08271331)) &&
                 caller >= emeraldAddress(0x082202dc) && caller < emeraldAddress(0x0822045e);
  if (!(receipt || pc == emeraldAddress(0x082202ab) || pc == emeraldAddress(0x0822043c)) ||
      word(0x02020010) != 0x0a010100 || word(0x02020014) != 0x00080f02 ||
      word(bg0) != 0xe215e214 || word(bg0 + 3 * 64 + 20) != 0xe21ce21b)
    return -1;
  unsigned trainer = word(0x03005d90);
  if (trainer < 0x02000000 || trainer > 0x02040000 - 0xb0 || (trainer & 3))
    return -1;
  unsigned amount = word(save + 0x490) ^ word(trainer + 0xac);
  return amount <= 999999 ? (int)amount : -1;
}

// ShowMoneyBox overwrites the beginning of the first prompt in
// gStringVar4. Restore both printed lines from the original message
// operand and keep the price comparison visible next to the question.
static bool vendingPrompt(char *text, size_t capacity, int balance) {
  if (balance < 0 || byte(emeraldAddress(0x08220296)) != 0x67)
    return false;
  unsigned label = 0;
  for (unsigned i = 0; i < 4; ++i)
    label |= byte(emeraldAddress(0x08220297) + i) << (8 * i);
  if (label < 0x08000000 || label > 0x09000000 - 80)
    return false;
  unsigned line = 0;
  while (line < 40 && byte(label + line) != 0xfe)
    ++line;
  char top[64], bottom[64];
  if (line == 40 ||
      !menuTextUntil(gameReadFrame(), label, line + 1, top, sizeof top, 0xfe) ||
      !menuText(gameReadFrame(), label + line + 1, 40, bottom, sizeof bottom))
    return false;
  int n = snprintf(text, capacity, "%s   ₽%d\n%s", top, balance, bottom);
  return n > 0 && (size_t)n < capacity;
}
