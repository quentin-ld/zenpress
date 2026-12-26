<?php
/**
 * Project-owned product loader for the integration suite (seed).
 *
 * Created once by the factory harness update and never overwritten. The
 * canonical tests/bootstrap.php requires this file after test-cache
 * validation and before the WordPress test library boots; it refuses to run
 * when this file is missing, because a suite that runs without the product
 * under test is a false green.
 *
 * WARNING: as shipped, this loader is EMPTY and the suite would run without
 * your product. Load the product here before running integration tests, e.g.
 * for a plugin whose main file is my-plugin.php at the project root:
 *
 * function my_plugin_tests_load_product(): void {
 *     require dirname(__DIR__) . '/my-plugin.php';
 * }
 * tests_add_filter('muplugins_loaded', 'my_plugin_tests_load_product');
 *
 * @package wp-harness
 */

declare(strict_types=1);

// Product loading goes here (see the example in the header comment).
