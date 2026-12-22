#include <stdio.h>
int main(void) {
  volatile double um = 1.0;
  double s = 0, x = um;
  for (int i = 0; i < 20000000; i++) { s += x * 0.5; x = x * 0.999999 + 0.000001; }
  printf("%.6f\n", s);
}
