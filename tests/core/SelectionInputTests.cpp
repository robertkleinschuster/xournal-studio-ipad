#include "../../app/Editor/XSSelectionInput.h"
#include <gtest/gtest.h>

TEST(SelectionInput, OnlyTheChosenDevicesSelectAndTransform) {
    EXPECT_TRUE(XSSelectionAllowsPencil(XSSelectionInputBoth));
    EXPECT_TRUE(XSSelectionAllowsFinger(XSSelectionInputBoth));
    EXPECT_TRUE(XSSelectionAllowsPencil(XSSelectionInputPencilOnly));
    EXPECT_FALSE(XSSelectionAllowsFinger(XSSelectionInputPencilOnly));
    EXPECT_FALSE(XSSelectionAllowsPencil(XSSelectionInputFingerOnly));
    EXPECT_TRUE(XSSelectionAllowsFinger(XSSelectionInputFingerOnly));
}

TEST(SelectionInput, MarginsAlwaysScrollWithOneFinger) {
    for (auto input : {XSSelectionInputBoth, XSSelectionInputPencilOnly, XSSelectionInputFingerOnly}) {
        EXPECT_EQ(1u, XSScrollTouches(XSSelectionAllowsFinger(input), false));
    }
    // Drawing tools use the same margin rule, with finger drawing both on and off.
    EXPECT_EQ(1u, XSScrollTouches(true, false));
    EXPECT_EQ(1u, XSScrollTouches(false, false));
}

TEST(SelectionInput, PaperScrollsWithOneFingerUnlessThatFingerEdits) {
    EXPECT_EQ(1u, XSScrollTouches(XSSelectionAllowsFinger(XSSelectionInputPencilOnly), true));
    EXPECT_EQ(2u, XSScrollTouches(XSSelectionAllowsFinger(XSSelectionInputFingerOnly), true));
    EXPECT_EQ(2u, XSScrollTouches(XSSelectionAllowsFinger(XSSelectionInputBoth), true));
    EXPECT_EQ(1u, XSScrollTouches(false, true)); // viewer / finger drawing off
    EXPECT_EQ(2u, XSScrollTouches(true, true));  // finger drawing / compact editing
}
