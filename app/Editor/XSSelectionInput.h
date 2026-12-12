// Selection input preference, stored by value. Default (0) preserves Pencil and finger selection.
// Plain rules shared with the Mac regression tests; UIKit supplies the touch location and device type.
#pragma once

typedef enum {
    XSSelectionInputBoth, XSSelectionInputPencilOnly, XSSelectionInputFingerOnly
} XSSelectionInput;

static inline int XSSelectionAllowsPencil(XSSelectionInput input) {
    return input != XSSelectionInputFingerOnly;
}

static inline int XSSelectionAllowsFinger(XSSelectionInput input) {
    return input != XSSelectionInputPencilOnly;
}

static inline unsigned XSScrollTouches(int fingerEdits, int onPage) {
    return fingerEdits && onPage ? 2 : 1;
}
