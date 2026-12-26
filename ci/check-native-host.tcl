# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file normalize [info script]]] freebsd-baseline.tcl]
::agent::ci::checkNativeHost
