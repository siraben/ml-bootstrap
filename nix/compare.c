/* kaem has no cmp. Check that a compiler reproduced its own image. */
#include <stdio.h>

int main(int argc, char **argv) {
  FILE *a = fopen(argv[1], "rb");
  FILE *b = fopen(argv[2], "rb");
  int c;
  if (a == NULL || b == NULL) return 1;
  do {
    c = fgetc(a);
    if (c != fgetc(b)) return 1;
  } while (c != EOF);
  return 0;
}
