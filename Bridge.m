// Deskjet Studio, GPL-2.0-or-later
#import "Bridge.h"
#include <cups/cups.h>
#include <libusb.h>
#define Q "HP_DESKJET_980C"
static NSString *str(const char *s) {
  return s ? [NSString stringWithUTF8String:s] ?: @"" : @"";
}
static int usbLink = 0, usbPort = -1;
int linkState(void) { return usbLink; }
int portStatus(void) { return usbPort; }
NSString *probe(void) {
  usbLink = 0;
  usbPort = -1;
  libusb_context *ctx = NULL;
  if (libusb_init(&ctx))
    return @"USB init error";
  libusb_device_handle *h = libusb_open_device_with_vid_pid(ctx, 1008, 12292);
  NSString *result = @"USB —";
  if (h) {
    unsigned char buf[1025] = {0};
    int n = libusb_control_transfer(h, 0xa1, 0, 0, 0, buf, 1024, 1800);
    result = n > 2 ? [[NSString alloc] initWithBytes:buf + 2
                                              length:n - 2
                                            encoding:NSISOLatin1StringEncoding]
                   : str(libusb_error_name(n));
    usbLink = n > 2 ? 2 : 1;
    unsigned char status = 0;
    // USB Printer Class 1.1, 4.2.2: one byte, read only.
    if (n > 2 && libusb_control_transfer(h, 0xa1, 1, 0, 0, &status, 1, 1800) == 1)
      usbPort = status;
    libusb_close(h);
  } else {
    // Present but not openable is not the same as unplugged.
    libusb_device **list = NULL;
    ssize_t count = libusb_get_device_list(ctx, &list);
    for (ssize_t i = 0; i < count; i++) {
      struct libusb_device_descriptor d;
      if (!libusb_get_device_descriptor(list[i], &d) && d.idVendor == 1008 &&
          d.idProduct == 12292) {
        usbLink = 1;
        result = @"USB busy";
      }
    }
    if (count >= 0)
      libusb_free_device_list(list, 1);
  }
  libusb_exit(ctx);
  return result;
}
NSDictionary *snapshot(void) {
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  cups_dest_t *dest = cupsGetNamedDest(NULL, Q, NULL);
  if (dest) {
    for (int i = 0; i < dest->num_options; i++)
      d[str(dest->options[i].name)] = str(dest->options[i].value);
    cupsFreeDests(1, dest);
    ipp_t *request = ippNewRequest(IPP_OP_GET_PRINTER_ATTRIBUTES);
    ippAddString(request, IPP_TAG_OPERATION, IPP_TAG_URI, "printer-uri", NULL,
                 "ipp://localhost/printers/" Q);
    const char *attrs[] = {"printer-state-message", "printer-state-reasons",
                           "printer-alert-description",
                           "printer-is-accepting-jobs"};
    ippAddStrings(request, IPP_TAG_OPERATION, IPP_TAG_KEYWORD,
                  "requested-attributes", 4, NULL, attrs);
    ipp_t *resp = cupsDoRequest(NULL, request, "/printers/" Q);
    if (resp) {
      for (int i = 0; i < 4; i++) {
        ipp_attribute_t *att = ippFindAttribute(resp, attrs[i], IPP_TAG_ZERO);
        if (att) {
          char v[1024];
          ippAttributeString(att, v, sizeof v);
          d[str(attrs[i])] = str(v);
        }
      }
      ippDelete(resp);
    }
  } else
    d[@"error"] = lastError();
  cups_job_t *j = NULL;
  int n = cupsGetJobs(&j, Q, 0, CUPS_WHICHJOBS_ALL);
  d[@"jobsOK"] = @(n >= 0 && cupsLastError() < IPP_STATUS_ERROR_BAD_REQUEST);
  NSMutableArray *jobs = [NSMutableArray array];
  for (int i = 0; i < n; i++) {
    int idn = j[i].id;
    NSMutableDictionary *row = [@{
      @"id" : @(idn),
      @"title" : str(j[i].title),
      @"state" : @(j[i].state),
      @"kb" : @(j[i].size),
      @"time" : @(j[i].creation_time)
    } mutableCopy];
    if (j[i].state <= 6) {
      ipp_t *r = ippNewRequest(IPP_OP_GET_JOB_ATTRIBUTES);
      char uri[128];
      snprintf(uri, sizeof uri, "ipp://localhost/jobs/%d", idn);
      ippAddString(r, IPP_TAG_OPERATION, IPP_TAG_URI, "job-uri", NULL, uri);
      ipp_t *a = cupsDoRequest(NULL, r, "/");
      if (a) {
        for (NSString *key in @[
               @"job-state-message", @"job-state-reasons",
               @"job-impressions-completed", @"job-impressions",
               @"job-k-octets-processed", @"job-media-progress"
             ]) {
          ipp_attribute_t *att =
              ippFindAttribute(a, key.UTF8String, IPP_TAG_ZERO);
          if (att) {
            char v[1024];
            ippAttributeString(att, v, sizeof v);
            row[key] = str(v);
          }
        }
        ippDelete(a);
      }
    }
    [jobs addObject:row];
  }
  if (n > 0)
    cupsFreeJobs(n, j);
  d[@"jobs"] = jobs;
  return d;
}
NSString *lastError(void) { return str(cupsLastErrorString()); }
int submit(NSString *file, NSString *title, NSDictionary *options) {
  cups_option_t *opts = NULL;
  int n = 0;
  for (NSString *k in options)
    n = cupsAddOption(k.UTF8String, [options[k] UTF8String], n, &opts);
  int num = cupsPrintFile(Q, file.fileSystemRepresentation, title.UTF8String, n,
                          opts);
  cupsFreeOptions(n, opts);
  return num;
}
NSString *action(int job, int code) {
  ipp_op_t ops[] = {IPP_OP_PAUSE_PRINTER, IPP_OP_RESUME_PRINTER,
                    IPP_OP_HOLD_JOB, IPP_OP_RELEASE_JOB, IPP_OP_CANCEL_JOB};
  if (code < 0 || code > 4 || ((code >= 2) != (job > 0)))
    return @"Invalid IPP operation";
  ipp_t *r = ippNewRequest(ops[code]);
  char uri[128];
  snprintf(uri, sizeof uri, "ipp://localhost/jobs/%d", job);
  ippAddString(r, IPP_TAG_OPERATION, IPP_TAG_URI,
               job ? "job-uri" : "printer-uri", NULL,
               job ? uri : "ipp://localhost/printers/" Q);
  ippAddString(r, IPP_TAG_OPERATION, IPP_TAG_NAME, "requesting-user-name", NULL,
               cupsUser());
  ipp_t *a = cupsDoRequest(NULL, r, job ? "/jobs/" : "/admin/");
  if (a)
    ippDelete(a);
  return cupsLastError() >= IPP_STATUS_ERROR_BAD_REQUEST ? lastError() : @"";
}
#ifdef CHECK
int main() {
  @autoreleasepool {
    NSLog(@"%@ %@", probe(),
          [snapshot() objectForKey:@"printer-state-message"]);
  }
}
#endif
