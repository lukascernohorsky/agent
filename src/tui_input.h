/* SPDX-License-Identifier: Apache-2.0 */
#ifndef AGENT_TUI_INPUT_H
#define AGENT_TUI_INPUT_H
/* Private frontend protocol. Unsupported hosts return 2 without changing
 * terminal state; ordinary CLI/TUI does not require this helper. */
int agent_tui_input(void);
#endif
