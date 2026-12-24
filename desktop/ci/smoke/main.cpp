#include <cstdio>
#ifdef BROKEN
#error broken on purpose
#endif
__declspec(noinline) int first(int x) { return x * 31 + 7; }
__declspec(noinline) int second(int x) { return x * 31 + 7; }   // the same code: folded by /OPT:ICF, two functions without it
int main(int argc, char **) {
	int (*volatile a)(int) = first, (*volatile b)(int) = second;
	std::printf("%s %d\n", (a == b) ? "folded" : "separate", a(argc) + b(argc));
}
