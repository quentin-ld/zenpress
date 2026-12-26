<?php
/**
 * Project-owned product loader for the integration suite (seed).
 *
 * W8.5 reprise réelle : rempli par l'opérateur sur le worktree réel selon la
 * checklist validée (F1, section 7) : loader du produit zenpress.php,
 * reporté depuis l'ancien tests/bootstrap.php (mode intégration, fonction
 * zenpress_tests_load_plugin — préservé byte-identique dans l'historique
 * Git du clone et dans /home/quentin/_DDEV/wp-harness-factory/.private/w8-5/preserved-legacy/zenpress/).
 *
 * The canonical tests/bootstrap.php requires this file after test-cache
 * validation and before the WordPress test library boots; it refuses to run
 * when this file is missing or empty, because a suite that runs without the
 * product under test is a false green.
 *
 * @package zenpress
 */

declare(strict_types=1);

/**
 * Load the plugin under test (same pattern as WP-CLI scaffold).
 *
 * @return void
 */
function zenpress_tests_load_product(): void {
	require dirname( __DIR__ ) . '/zenpress.php';
}

tests_add_filter( 'muplugins_loaded', 'zenpress_tests_load_product' );
