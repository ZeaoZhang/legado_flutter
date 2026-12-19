// Services unified export file
// Only exports services that actually exist

// Root level services
export 'app_lifecycle_service.dart';
export 'book_source_explore_service.dart';
export 'book_source_service.dart';
export 'state_persistence_service.dart';

// Accessibility services
export 'accessibility/accessibility_system.dart';
export 'accessibility/haptic_feedback_type.dart';

// Annotation services
export 'annotation/annotation_service.dart';
export 'annotation/text_selection_service.dart';

// Backup services
export 'backup/backup_service.dart';

// Batch services
export 'batch/batch_selection_provider.dart';

// Browser services
export 'browser/browser_service.dart';

// Cache services
export 'cache/cache_management_service.dart';
export 'cache/cache_optimizer.dart';
export 'cache/chapter_cache_service.dart';
export 'cache/advanced_cache_manager.dart' hide CacheStats;
export 'cache/preload_manager.dart';
// Removed preload_service.dart - requires battery_plus and connectivity_plus packages

// Customization services
export 'customization/customization_service.dart';

// Database services
export 'database/database_service.dart';

// Device services
export 'device/brightness_control_service.dart';

// Dictionary services
export 'dict/dict_service.dart';

// Edit services
export 'edit/content_edit_service.dart';

// EPUB services
export 'epub/epub_font_manager.dart';
export 'epub/epub_parser_service.dart';
export 'epub/epub_render_optimizer.dart' show EpubRenderOptimizer;
export 'epub/epub_style_service.dart';

// Export services
export 'export/book_export_service.dart';
export 'export/config_export_service.dart';

// File services
export 'file/backup_recovery_service.dart';
export 'file/epub_parser.dart';
export 'file/file_service.dart';
export 'file/file_import_service.dart';
export 'file/storage_analytics_service.dart';
export 'file/storage_manager.dart';
export 'file/txt_parser.dart';

// Font services
export 'font/font_manager_service.dart';

// Gesture services
export 'gesture/gesture_system.dart';

// JavaScript services
export 'javascript/js_engine.dart';

// Localization services
export 'localization/localization_system.dart';

// Login services
// Removed login_service.dart - requires javascript_engine.dart file

// Performance services
export 'performance/concurrency_manager.dart';
export 'performance/optimized_js_engine.dart';
export 'performance/performance_monitor.dart';
export 'performance/performance_optimization_service.dart';
export 'performance/rule_cache_service.dart';
export 'performance/timeout_controller.dart';

// QR Code services
export 'qrcode/qrcode_import_handler.dart';
export 'qrcode/qrcode_service.dart';

// Reading services
export 'reading/book_reading_service.dart';
export 'reading/bookmark_service.dart';
export 'reading/delegates/cover_page_delegate.dart';
export 'reading/delegates/fade_page_delegate.dart';
export 'reading/delegates/none_page_delegate.dart';
export 'reading/delegates/rotation3d_page_delegate.dart';
export 'reading/delegates/scale_page_delegate.dart';
export 'reading/delegates/scroll_page_delegate.dart';
export 'reading/delegates/simulation_page_delegate.dart';
export 'reading/delegates/slide_page_delegate.dart';
export 'reading/font_service.dart';
export 'reading/page_animation_manager.dart';
export 'reading/page_delegate.dart';
export 'reading/read_config_service.dart';

export 'reading/read_record_service.dart' hide ReadingStats;
export 'reading/reading_progress_manager.dart' show ReadingProgressManager;
export 'reading/replace_service.dart';
export 'reading/text_page_factory.dart';

// Replace services
export 'replace/effective_replace_service.dart';
export 'replace/replace_preview_service.dart';

// Script services
export 'script/analyze_by_jsonpath.dart';
export 'script/analyze_by_jsoup.dart';
export 'script/analyze_by_regex.dart';
export 'script/analyze_by_xpath.dart';
export 'script/rss_rule_analyzer.dart';
export 'script/book_source_rule_analyzer.dart';
export 'script/rule_parsers.dart';
export 'javascript/javascript_exceptions.dart';

// Search services
export 'search/search_content_service.dart';

// Settings services
export 'settings/config_export_import_service.dart';
export 'settings/config_reset_service.dart';
export 'settings/settings_service.dart';

// Subscription services
export 'subscription/rule_subscription_service.dart';
export 'subscription/subscription_auto_update_service.dart';

// Sync services
export 'sync/book_source_sync_service.dart';
export 'sync/bookmark_sync_service.dart';
export 'sync/config_sync_service.dart';
export 'sync/conflict_resolution_service.dart';
// Removed incremental_sync_service.dart - requires webdav/webdav_service.dart
export 'sync/reading_progress_sync_service.dart';
export 'sync/replace_rule_sync_service.dart';
export 'sync/rss_source_sync_service.dart';
export 'sync/source_sync_coordinator.dart';
export 'sync/sync_log_service.dart';
export 'sync/sync_queue_service.dart';
// Removed webdav_sync_manager.dart - requires webdav/webdav_service.dart

// Text action services
export 'text_action/dictionary_service.dart';
export 'text_action/text_action_service.dart';
export 'text_action/translation_service.dart';

// Theme services
export 'theme/theme_builder_service.dart';
export 'theme/theme_scheduler_service.dart';
export 'theme/theme_service.dart';

// TTS services
export 'tts/tts_service.dart';

// Update services
export 'update/app_update_service.dart';

// WebSocket services
export 'websocket/client/websocket_client_service.dart';
export 'websocket/handlers/base_handler.dart';
export 'websocket/handlers/heartbeat_handler.dart';
export 'websocket/handlers/notification_handler.dart';
export 'websocket/handlers/remote_control_handler.dart';
export 'websocket/handlers/sync_handler.dart';
export 'websocket/websocket_server.dart';
