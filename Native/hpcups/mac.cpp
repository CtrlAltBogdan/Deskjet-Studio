// Deskjet Studio: the only new code in this folder. GPL-2.0-or-later.
// Replaces HPLIP's plugin/config helpers and limits the encapsulator factory
// to PCL3GUI (DJ9xxVIP), the only path used by the Deskjet 980C.
#include "EncapsulatorFactory.h"
#include "Pcl3Gui2.h"
#include "utils.h"
#include <unistd.h>

extern "C" unsigned char IsChromeOs(void) { return 1; }  // skips D-Bus setup
extern "C" int getHPLogLevel() { return 0; }
extern "C" int createTempFile(char *name, FILE **file) {
  int fd = mkstemp(name);
  if (fd >= 0) *file = fdopen(fd, "w+");
  return fd;
}
Encapsulator *EncapsulatorFactory::GetEncapsulator(char *tech) {
  return tech && !strcmp(tech, "pcl3gui2") ? new Pcl3Gui2() : NULL;
}
