import type { SponsorConfig } from "../types/sponsorConfig";

export const sponsorConfig: SponsorConfig = {
	// 页面标题，如果留空则使用 i18n 中的翻译
	title: "",

	// 页面描述文本，如果留空则使用 i18n 中的翻译
	description: "",

	// 打赏用途说明
	usage:
		"您的打赏将用于服务器维护、内容创作和功能开发，帮助我持续提供优质内容。",

	// 是否显示打赏者列表
	showSponsorsList: true,

	// 是否显示评论区，需要先在commentConfig.ts启用评论系统
	showComment: true,

	// 是否在文章详情页底部显示打赏按钮
	showButtonInPost: true,

	// 打赏方式列表
	methods: [
		{
			name: "USDT",
			icon: "simple-icons:tether",
			// 收款码图片路径（需要放在 public 目录下）
			qrCode: "/assets/images/sponsor/safepal.jpg",
			link: "",
			description: "使用虚拟币支付 请务必确认地址和转账链是否正确",
			enabled: true,
		},
		{
			name: "微信",
			icon: "fa7-brands:weixin",
			qrCode: "/assets/images/sponsor/wechat_sponsor.png",
			link: "",
			description: "使用 微信 扫码赞助",
			enabled: true,
		},
		{
			name: "Github",
			icon: "fa7-brands:github",
			qrCode: "",
			link: "https://github.com/Eterpy",
			description: "喜欢我的项目就点个Star好啦❤️",
			enabled: true,
		},
	],

	// 打赏者列表（可选）
	sponsors: [],
};
