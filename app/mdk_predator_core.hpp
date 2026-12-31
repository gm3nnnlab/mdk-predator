/*
 * C library API, declared inside the external app's namespace.
 */

#ifndef __MDK_PREDATOR_CORE_H__
#define __MDK_PREDATOR_CORE_H__

// Mayhem links code into the .ppma by section name, and only names that carry
// ui::external_app::mdk_predator match. Plain C symbols would land in the
// firmware image instead, so the library is compiled in this namespace.
// System headers come first: they must not be opened inside it.
#include <math.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

namespace ui::external_app::mdk_predator {

#include "mdk_predator.h"
#include "input_validation.h"
#include "hal/hal.h"
#include "automotive/key_fob_analyzer.h"
#include "automotive/rolling_code_tester.h"
#include "wireless/wifi_analyzer.h"
#include "wireless/bluetooth_analyzer.h"
#include "wireless/subghz_analyzer.h"
#include "crypto/crypto_analyzer.h"

}  // namespace ui::external_app::mdk_predator

#endif  /*__MDK_PREDATOR_CORE_H__*/
