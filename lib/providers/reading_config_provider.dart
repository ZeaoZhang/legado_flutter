// ReadingConfigProvider type alias for backward compatibility
//
// This file provides a type alias to maintain compatibility with code
// that references ReadingConfigProvider while using the unified ReadBookProvider.

import 'package:legado_ios/providers/reader_provider.dart';

/// Type alias for backward compatibility.
/// Use ReadBookProvider directly in new code.
typedef ReadingConfigProvider = ReadBookProvider;
