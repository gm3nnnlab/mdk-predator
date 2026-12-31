/*
 * C library sources, compiled inside the external app's namespace.
 * See mdk_predator_core.hpp for the reason.
 */

#include "mdk_predator_core.hpp"

namespace ui::external_app::mdk_predator {

#include "hal/hal.c"
#include "src/mdk_predator.c"
#include "src/automotive/key_fob_analyzer.c"
#include "src/automotive/rolling_code_tester.c"
#include "src/wireless/wifi_analyzer.c"
#include "src/wireless/bluetooth_analyzer.c"
#include "src/wireless/subghz_analyzer.c"
#include "src/crypto/crypto_analyzer.c"

}  // namespace ui::external_app::mdk_predator
