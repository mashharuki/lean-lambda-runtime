import type { Config } from "@docusaurus/types";

const config: Config = {
  title: "Lean Lambda Runtime",
  tagline: "Bringing Formal Verification to Serverless Computing.",
  favicon: "img/favicon.svg",
  url: "https://mashharuki.github.io",
  baseUrl: "/lean-lambda-runtime/",
  organizationName: "mashharuki",
  projectName: "lean-lambda-runtime",
  onBrokenLinks: "throw",
  markdown: { mermaid: true },
  themes: ["@docusaurus/theme-mermaid"],
  presets: [["classic", {
    docs: {
      routeBasePath: "docs",
      sidebarPath: "./sidebars.ts",
      editUrl: "https://github.com/mashharuki/lean-lambda-runtime/edit/main/website/",
    },
    blog: false,
    theme: { customCss: "./src/css/custom.css" },
  }]],
  themeConfig: {
    navbar: {
      title: "Lean Lambda Runtime",
      logo: { alt: "Lean Lambda Runtime", src: "img/logo.svg" },
      items: [
        { to: "/docs/intro", label: "Documentation", position: "left" },
        { to: "/docs/architecture", label: "Architecture", position: "left" },
        { href: "https://github.com/mashharuki/lean-lambda-runtime", label: "GitHub", position: "right" },
      ],
    },
    footer: {
      style: "dark",
      links: [
        { title: "Documentation", items: [
          { label: "Quick start", to: "/docs/intro" },
          { label: "Specification", to: "/docs/specification" },
          { label: "Roadmap", to: "/docs/roadmap" },
        ] },
        { title: "Project", items: [
          { label: "GitHub", href: "https://github.com/mashharuki/lean-lambda-runtime" },
          { label: "Changelog", href: "https://github.com/mashharuki/lean-lambda-runtime/blob/main/CHANGELOG.md" },
        ] },
      ],
      copyright: "Copyright © 2026 lean-lambda-runtime contributors. Apache-2.0.",
    },
    prism: { additionalLanguages: ["lean"] },
  },
};

export default config;
