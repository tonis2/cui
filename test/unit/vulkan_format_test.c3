module cui_tests::vulkan_format;

import cui::vulkan;
import vk;
import std::core::test;

fn void test_rgba_texture_format_matches_target_space() @test
{
	test::eq(vulkan::rgba_texture_format(vk::Format.FORMAT_R8G8B8A8_SRGB), vk::Format.FORMAT_R8G8B8A8_SRGB);
	test::eq(vulkan::rgba_texture_format(vk::Format.FORMAT_B8G8R8A8_SRGB), vk::Format.FORMAT_R8G8B8A8_SRGB);
	test::eq(vulkan::rgba_texture_format(vk::Format.FORMAT_A8B8G8R8_SRGB_PACK32), vk::Format.FORMAT_R8G8B8A8_SRGB);

	test::eq(vulkan::rgba_texture_format(vk::Format.FORMAT_B8G8R8A8_UNORM), vk::Format.FORMAT_R8G8B8A8_UNORM);
	test::eq(vulkan::rgba_texture_format(vk::Format.FORMAT_R8G8B8A8_UNORM), vk::Format.FORMAT_R8G8B8A8_UNORM);
	test::eq(vulkan::rgba_texture_format(vk::Format.FORMAT_UNDEFINED), vk::Format.FORMAT_R8G8B8A8_UNORM);
}
