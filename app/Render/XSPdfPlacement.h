// Where a background PDF page lies on its note page: its crop box, turned by /Rotate, scaled to fit the page (also up,
// as Xournal++ does), in page units (points, y down). The renderer draws through it; links, text selection and the
// scanned pages' recognition map through it (app/Pdf).
#pragma once

#import <CoreGraphics/CoreGraphics.h>

#include <math.h>

/// PDF user space -> page units of a page w x h.
static inline CGAffineTransform XSPdfPageTransform(CGPDFPageRef pdfPage, double w, double h) {
    CGRect box = CGPDFPageGetBoxRect(pdfPage, kCGPDFCropBox);
    int rotation = CGPDFPageGetRotationAngle(pdfPage);
    double bw = rotation % 180 ? box.size.height : box.size.width, bh = rotation % 180 ? box.size.width : box.size.height;
    // GetDrawingTransform never scales up; scaled to fill the page as Xournal does
    double s = fmin(w / bw, h / bh);
    if (s < 1) s = 1;
    CGAffineTransform t = CGPDFPageGetDrawingTransform(pdfPage, kCGPDFCropBox, CGRectMake(0, 0, w / s, h / s), 0, true);
    CGAffineTransform m = CGAffineTransformConcat(t, CGAffineTransformMakeScale(s, s));
    return CGAffineTransformConcat(m, CGAffineTransformMake(1, 0, 0, -1, 0, h));   // y down
}
