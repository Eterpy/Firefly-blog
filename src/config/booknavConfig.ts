import type { BooknavGroup, BooknavPageConfig } from "../types/booknavConfig";

// 书签导航页面配置
export const booknavPageConfig: BooknavPageConfig = {
	// 页面标题，如果留空则使用 i18n 中的翻译
	title: "",

	// 页面描述文本，如果留空则使用 i18n 中的翻译
	description: "",

	// favicon 自动获取配置
	favicon: {
		// 书签未填写 icon 时，是否自动获取目标站点的 favicon 图标
		enabled: true,

		// favicon 接口地址，{domain} 为占位符，会被替换成目标站点域名
		// 更换接口只需保证地址里含有 {domain}，例如：
		//   https://a.favicon.im/{domain}
		//   https://favicon.im/{domain}
		api: "https://a.favicon.im/{domain}",
	},
};

// 书签导航配置
// 每个数组项是一个分类组，分类组内的 items 是该分类下的书签
export const booknavConfig: BooknavGroup[] = [
	{
		id: "my-sites",
		name: "我的网站",
		icon: "material-symbols:link",
		desc: "自托管服务与常用站点",
		weight: 100,
		items: [
			{
				title: "Nextcloud",
				url: "https://cloud.eternge.de",
				desc: "个人私有云盘",
				icon: "simple-icons:nextcloud",
				weight: 10,
			},
			{
				title: "兰空图床",
				url: "https://img.eternge.de",
				desc: "自托管图床服务",
				icon: "fa7-solid:image",
				weight: 9,
			},
			{
				title: "Komari Monitor",
				url: "https://monitor.eternge.cc",
				desc: "服务器状态监控",
				icon: "fa7-solid:server",
				weight: 8,
			},
		],
	},
];
