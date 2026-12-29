// Copyright (c) 2025 Jonas van den Berg
// This file is licensed under the BSD 3-Clause License.

#ifndef MEDIAREMOTEADAPTER_ADAPTER_GET_H
#define MEDIAREMOTEADAPTER_ADAPTER_GET_H

#import <Foundation/Foundation.h>

NSDictionary *internal_get(BOOL isTestMode);
// Exported by FreeGlyph. nil reads every application.
NSArray *internal_get_for_bundle(NSString *bundleIdentifier);

#endif // MEDIAREMOTEADAPTER_ADAPTER_GET_H
