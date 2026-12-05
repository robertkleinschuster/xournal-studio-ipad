// The test runner's main (the Windows repo links gtest_main; here it is one line of our own).
#include <gtest/gtest.h>

int main(int argc, char** argv)
{
    testing::InitGoogleTest(&argc, argv);
    return RUN_ALL_TESTS();
}
