#include "gen.h"
#include <cstdio>
int One();
int Two();
int main() {
	printf("%d", GEN + Two() + One());
}
