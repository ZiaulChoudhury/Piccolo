#include "piccolo.h"

int main(void)
{
    int a = 17;
    int b = 25;
    int sum = a + b;

    piccolo_printf("a+b=%d\n", sum);

    if (sum != 42)
        piccolo_fail(1);

    piccolo_pass();
    return 0;
}
