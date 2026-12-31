// Deskjet Studio, GPL-2.0-or-later
// PDF -> CUPS raster with the page headers of HPLIP's hp-deskjet_980c.ppd.
// djrender in.pdf out.ras dpi(300|600) quality(-1|0|1) gray(0|1|2) media(0|3|4) duplex(none|long|short)
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#include <cups/raster.h>
#include <fcntl.h>
#include <unistd.h>

int main(int argc, char **argv) {
  @autoreleasepool {
    if (argc != 8) {
      fprintf(stderr, "usage: djrender in.pdf out.ras dpi quality gray media duplex\n");
      return 2;
    }
    int dpi = atoi(argv[3]), quality = atoi(argv[4]), gray = atoi(argv[5]), media = atoi(argv[6]);
    BOOL longEdge = !strcmp(argv[7], "long"), shortEdge = !strcmp(argv[7], "short");
    BOOL duplex = longEdge || shortEdge;
    if ((dpi != 300 && dpi != 600) || quality < -1 || quality > 1 || gray < 0 || gray > 2 ||
        (media != 0 && media != 3 && media != 4) || (!duplex && strcmp(argv[7], "none")))
      return fprintf(stderr, "bad option\n"), 2;
    CGPDFDocumentRef pdf = CGPDFDocumentCreateWithURL(
        (__bridge CFURLRef)[NSURL fileURLWithPath:@(argv[1])]);
    size_t pages = pdf ? CGPDFDocumentGetNumberOfPages(pdf) : 0;
    if (!pages) return fprintf(stderr, "cannot read PDF\n"), 1;
    // Point values come from the PPD: A4 and A4.Duplex (26), Letter and Letter.Duplex (2).
    CGRect box = CGPDFPageGetBoxRect(CGPDFDocumentGetPage(pdf, 1), kCGPDFMediaBox);
    BOOL a4 = fabs(box.size.width - 595) < 3 && fabs(box.size.height - 842) < 3;
    BOOL letter = fabs(box.size.width - 612) < 3 && fabs(box.size.height - 792) < 3;
    if (!a4 && !letter) return fprintf(stderr, "only portrait A4 and Letter are supported\n"), 1;
    double paperH = a4 ? 841.68 : 792;
    unsigned w = a4 ? 595 : 612, h = duplex ? (a4 ? 833 : 783) : (a4 ? 842 : 792);
    unsigned left = 18, right = a4 ? 577 : 594;
    // Simplex: 0.125 in top. Duplex: 0.5 in at both ends, as HPIJS requires.
    unsigned bottom = duplex ? 27 : 36, top = duplex ? h - 36 : h - 9;
    cups_page_header2_t H = {0};
    strcpy(H.MediaClass, "PwgRaster");
    H.MediaClass[0] = 0;
    snprintf(H.OutputType, sizeof H.OutputType, "%d", quality);
    H.HWResolution[0] = H.HWResolution[1] = dpi;
    H.ImagingBoundingBox[0] = left; H.ImagingBoundingBox[1] = bottom;
    H.ImagingBoundingBox[2] = right; H.ImagingBoundingBox[3] = top;
    H.Margins[0] = left; H.Margins[1] = bottom;
    H.PageSize[0] = w; H.PageSize[1] = h;
    H.NumCopies = 1;
    H.MediaPosition = 7;  // InputSlot Auto
    H.Duplex = duplex; H.Tumble = shortEdge;
    H.cupsWidth = (right - left) * dpi / 72;
    H.cupsHeight = (top - bottom) * dpi / 72;
    H.cupsMediaType = media;
    H.cupsBitsPerColor = 8; H.cupsBitsPerPixel = 24;
    H.cupsBytesPerLine = H.cupsWidth * 3;
    H.cupsColorOrder = CUPS_ORDER_CHUNKED;
    H.cupsColorSpace = CUPS_CSPACE_RGB;
    H.cupsNumColors = 3;
    H.cupsRowStep = gray;  // 0 colour, 1 composite gray, 2 black pen only
    H.cupsInteger[0] = a4 ? 26 : 2;
    strcpy(H.cupsPageSizeName, a4 ? (duplex ? "A4.Duplex" : "A4") : (duplex ? "Letter.Duplex" : "Letter"));

    int fd = open(argv[2], O_WRONLY | O_CREAT | O_TRUNC, 0600);
    cups_raster_t *ras = fd < 0 ? NULL : cupsRasterOpen(fd, CUPS_RASTER_WRITE);
    if (!ras) return fprintf(stderr, "cannot write raster\n"), 1;
    size_t total = duplex ? pages + (pages & 1) : pages;  // cupsEvenDuplex: True
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    size_t row = (size_t)H.cupsWidth * 4;
    unsigned char *pix = malloc(row * H.cupsHeight), *line = malloc(H.cupsBytesPerLine);
    int status = 0;
    for (size_t n = 1; n <= total && !status; n++) {
      memset(pix, 255, row * H.cupsHeight);
      CGContextRef c = CGBitmapContextCreate(pix, H.cupsWidth, H.cupsHeight, 8, row, space,
                                             kCGImageAlphaNoneSkipLast);
      if (n <= pages) {
        double s = dpi / 72.0;
        CGContextScaleCTM(c, s, s);
        // The bitmap starts `top margin` below the physical top edge.
        double originY = paperH - (h - top) - (double)H.cupsHeight / s;
        CGContextTranslateCTM(c, -(double)left, -originY);
        CGPDFPageRef page = CGPDFDocumentGetPage(pdf, n);
        CGContextConcatCTM(c, CGPDFPageGetDrawingTransform(page, kCGPDFMediaBox,
                                 CGRectMake(0, 0, box.size.width, paperH), 0, true));
        CGContextDrawPDFPage(c, page);
      }
      CGContextFlush(c);
      CGContextRelease(c);
      cupsRasterWriteHeader2(ras, &H);
      // Long edge: HPLIP always sends ESC&l2S and turns the back image by 180.
      BOOL turn = longEdge && n % 2 == 0;
      for (unsigned y = 0; y < H.cupsHeight && !status; y++) {
        unsigned char *src = pix + row * (turn ? H.cupsHeight - 1 - y : y);
        for (unsigned x = 0; x < H.cupsWidth; x++) {
          unsigned char *p = src + 4 * (turn ? H.cupsWidth - 1 - x : x);
          if (gray) {
            // HPLIP would send colour and rely on the firmware's gray mode alone.
            memset(line + x * 3, (p[0] * 54 + p[1] * 183 + p[2] * 19 + 128) >> 8, 3);
          } else {
            memcpy(line + x * 3, p, 3);
          }
        }
        if (cupsRasterWritePixels(ras, line, H.cupsBytesPerLine) != H.cupsBytesPerLine) status = 1;
      }
    }
    cupsRasterClose(ras);
    close(fd);
    printf("%zu %zu %u %u\n", pages, total, H.cupsWidth, H.cupsHeight);
    return status;
  }
}
