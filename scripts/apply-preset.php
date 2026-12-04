<?php

/**
 * TemanNebula - Burgundy preset
 *
 * Applies a full burgundy palette to the Nebula theme and enables it.
 * Values are stored the same way Blueprint stores them (serialized strings).
 *
 * Usage: php apply-preset.php [nebula-version]
 * Example: php apply-preset.php 1.8-3
 */

$panel = getenv('PTERODACTYL_DIR') ?: '/var/www/pterodactyl';
$version = $argv[1] ?? '1.8-3';

if (!is_file($panel . '/artisan')) {
    fwrite(STDERR, "Pterodactyl panel not found at {$panel}\n");
    exit(1);
}

require $panel . '/vendor/autoload.php';
$app = require $panel . '/bootstrap/app.php';
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();

use Illuminate\Support\Facades\DB;

if (!DB::getSchemaBuilder()->hasTable('settings')) {
    fwrite(STDERR, "settings table not found. Is this a Pterodactyl panel?\n");
    exit(1);
}

$appUrl = rtrim((string) (config('app.url') ?: getenv('APP_URL') ?: 'http://localhost'), '/');
$bgUrl = $appUrl . '/nebula-burgundy-bg.webp?v=burgundy-1';

$initKey = 'init' . str_replace('.', '_', $version);

/**
 * Palette values were sampled from the bundled anime artwork.
 * White text is guaranteed to have a strong contrast against every
 * background used by the palette (all pairs are >= 4.5:1).
 */
$values = [
    // Dashboard / page
    'palette_dashboard_1' => '#FFFFFF', // primary text
    'palette_dashboard_2' => '#F0DEE9', // primary text hover / links
    'palette_dashboard_3' => '#3E0820', // cards, boxes
    'palette_dashboard_4' => '#4D102A', // card hover
    'palette_dashboard_5' => '#5C1B36', // card active
    'palette_dashboard_6' => '#631C38', // selected
    'palette_dashboard_7' => '#1C010E', // page background
    'palette_dashboard_8' => '#7A1E3E', // button
    'palette_dashboard_9' => '#A33A5E', // button hover

    // Sidebar
    'palette_sidebar_1' => '#FFFFFF', // sidebar text
    'palette_sidebar_2' => '#F0DEE9', // sidebar text hover
    'palette_sidebar_3' => '#3E0820', // sidebar button
    'palette_sidebar_4' => '#4D102A', // sidebar button hover
    'palette_sidebar_5' => '#5C1B36', // sidebar button active
    'palette_sidebar_6' => '#631C38', // sidebar selected
    'palette_sidebar_7' => '#1A0410', // sidebar background
    'palette_sidebar_8' => '#7A1E3E', // sidebar active button

    // Login / authentication
    'palette_auth_1' => '#1C010E', // wallpaper fallback
    'palette_auth_2' => '#3E0820', // login card
    'palette_auth_3' => '#4D102A', // input background
    'palette_auth_4' => '#6D3450', // input border
    'palette_auth_5' => '#FF6B8A', // input error / accent
    'palette_auth_6' => '#7A1E3E', // login button
    'palette_auth_7' => '#F0DEE9', // muted text

    // Theme setup / layout
    $initKey            => 'yes',
    'background_image'  => $bgUrl,
    'auth_background_image' => $bgUrl,
    'background_appearance' => '0',
    'auth_background_appearance' => '0',
    'dashboard_transparency' => '0',
    'sidebar_background' => 'default',
    'server_list' => 'cards',
    'border_radius' => '10',
    'sidebar_border_radius' => '10',
    'watermark' => '1',
    'watermark_auth' => '1',
    'icon_fallback' => 'bootstrap',
    'page_indexing' => '1',
    'keyboard_shortcuts' => '1',
    'keybind_icons' => '1',
    'sidebar_hover_tooltip' => '1',
    'server_overview_graphs' => '1',
    'server_colored_power' => '0',
    'sidebar_always_visible_buttons' => '1',
    'website_links' => '0',
    'alert' => '0',
    'reset' => '0',
];

$count = 0;
foreach ($values as $key => $value) {
    DB::table('settings')->updateOrInsert(
        ['key' => 'nebula::' . $key],
        ['value' => serialize($value)]
    );
    $count++;
}

// Make sure the theme is not stuck in maintenance mode.
try {
    \Illuminate\Support\Facades\Artisan::call('up');
} catch (\Throwable $e) {
    // Ignore; the panel might not be in maintenance mode.
}

echo "TemanNebula burgundy preset applied.\n";
echo "Settings written: {$count}\n";
echo "Background image: {$bgUrl}\n";
echo "Nebula version: {$version}\n";
