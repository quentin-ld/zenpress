<?php
/**
 * Tests for preset defaults.
 *
 * @package zenpress
 */

declare( strict_types=1 );

/**
 * Preset metadata guarantees.
 */
final class PresetDefaultsTest extends WP_UnitTestCase {

	/**
	 * The preset ids the settings UI offers.
	 *
	 * @var array<int, string>
	 */
	private const PRESET_IDS = array( 'corporate-website', 'blog', 'ecommerce' );

	/**
	 * REST link removal is opt-in, not part of any preset.
	 *
	 * The snippet stays available as a manual toggle; a preset must not enable
	 * it. The title assertion proves the metadata file is present and loaded,
	 * so deleting the snippet cannot make this test pass vacuously.
	 *
	 * @return void
	 */
	public function test_remove_rest_api_link_is_not_enabled_by_a_preset(): void {
		$result = zenpress_extract_snippet_metadata( 'remove-rest-api-link' );

		self::assertSame( 'Remove REST API links from page source', $result['title'] );
		self::assertSame( array(), $result['preset'] );
	}

	/**
	 * REST access restriction is already opt-in, and stays that way.
	 *
	 * @return void
	 */
	public function test_disable_rest_api_is_not_enabled_by_a_preset(): void {
		$result = zenpress_extract_snippet_metadata( 'disable-rest-api' );

		self::assertSame( 'Limit REST API to logged-in users', $result['title'] );
		self::assertSame( array(), $result['preset'] );
	}

	/**
	 * REST link removal stays out of the bulk "Enable all" action.
	 *
	 * @return void
	 */
	public function test_remove_rest_api_link_is_excluded_from_enable_all(): void {
		$result = zenpress_extract_snippet_metadata( 'remove-rest-api-link' );

		self::assertSame( 'Remove REST API links from page source', $result['title'] );
		self::assertFalse( $result['enable_all'] );
	}

	/**
	 * Other snippets keep the bulk-enable default.
	 *
	 * @return void
	 */
	public function test_other_snippets_are_included_in_enable_all_by_default(): void {
		$result = zenpress_extract_snippet_metadata( 'block-user-enumeration' );

		self::assertTrue( $result['enable_all'] );
	}

	/**
	 * Every shipped preset reference names a real preset.
	 *
	 * A typo silently removes a snippet from every preset, or adds a dead id
	 * the UI never applies. The minimum count keeps the sweep from passing
	 * because every preset array was emptied.
	 *
	 * @return void
	 */
	public function test_every_shipped_preset_reference_names_a_known_preset(): void {
		$files = glob( ZENPRESS_PLUGIN_DIR . 'inc/snippets/meta/*.meta.php' );
		self::assertNotEmpty( $files, 'No snippet metadata files found.' );

		$checked = 0;
		foreach ( $files as $file ) {
			$name   = basename( $file, '.meta.php' );
			$result = zenpress_extract_snippet_metadata( $name );

			foreach ( $result['preset'] as $preset ) {
				self::assertTrue(
					in_array( $preset, self::PRESET_IDS, true ),
					"{$name} references unknown preset '{$preset}'"
				);
				++$checked;
			}
		}

		self::assertGreaterThan( 30, $checked, 'The sweep covered suspiciously few preset references.' );
	}
}
