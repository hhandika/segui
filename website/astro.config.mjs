// @ts-check
import { defineConfig } from "astro/config";
import starlight from "@astrojs/starlight";
import tailwindcss from "@tailwindcss/vite";
import markdoc from "@astrojs/markdoc";

// https://astro.build/config
export default defineConfig({
  site: "https://segul.app",
  // Keep links from the former Docusaurus site working.
  redirects: {
    "/docs": "/docs/intro/",
    "/blog": "/",
    "/blog/2023/07/08/updates": "/",
    "/docs/category/installation": "/docs/installation/intro/",
    "/docs/category/gui-usages": "/docs/gui-usage/intro/",
    "/docs/category/cli-usages": "/docs/cli-usage/intro/",
    "/docs/category/api-usages": "/docs/api-usage/",
    "/docs/category/agent-usage": "/docs/agent-usage/intro/",
    "/docs/category/python": "/docs/api-usage/python/intro/",
    "/docs/category/advanced-guides": "/docs/advance-guides/architecture/",
    "/docs/category/tutorials": "/docs/tutorials/tutorial-1/",
    "/docs/cli-usage/genomic-convert": "/docs/cli-usage/maf-convert/",
    // Genomic summary pages split into reads and contigs.
    "/docs/cli-usage/genomic-summary": "/docs/cli-usage/read-summary/",
    "/docs/gui-usage/genomic": "/docs/gui-usage/read-summary/",
    "/docs/api-usage/python/genomic_summary":
      "/docs/api-usage/python/read_summary/",
    // CLI installation methods now share one page.
    "/docs/installation/install_binary":
      "/docs/installation/install_cli/#pre-compiled-binary",
    "/docs/installation/install_conda": "/docs/installation/install_cli/#conda",
    "/docs/installation/install_cargo": "/docs/installation/install_cli/#cargo",
    "/docs/installation/install_source":
      "/docs/installation/install_cli/#source-code",
    "/docs/installation/install_dev":
      "/docs/installation/install_cli/#source-code",
    // Pipeline integration moved to the command line tutorials.
    "/docs/advance-guides/pipeline": "/docs/tutorials/intro/#command-line",
  },
  integrations: [
    starlight({
      title: "SEGUL",
      description:
        "SEGUL is an ultrafast, memory-efficient, and mobile-friendly phylogenomic toolkit.",
      logo: {
        src: "./src/assets/logo.svg",
      },
      favicon: "/favicon.ico",
      head: [
        {
          tag: "link",
          attrs: { rel: "icon", type: "image/svg+xml", href: "/logo.svg" },
        },
      ],
      customCss: ["./src/styles/global.css"],
      components: {
        Footer: "./src/components/Footer.astro",
      },
      editLink: {
        baseUrl: "https://github.com/hhandika/segui/edit/main/website/",
      },
      lastUpdated: true,
      social: [
        {
          icon: "github",
          label: "GitHub",
          href: "https://github.com/hhandika/segul",
        },
      ],
      sidebar: [
        { label: "Introduction", slug: "docs/intro" },
        { label: "Quick Start", slug: "docs/quick_start" },
        { label: "CLI vs GUI vs Python", slug: "docs/cli_gui" },
        { label: "Features", slug: "docs/features" },
        {
          label: "Installation",
          collapsed: true,
          items: [{ autogenerate: { directory: "docs/installation" } }],
        },
        {
          label: "GUI Usages",
          collapsed: true,
          items: [{ autogenerate: { directory: "docs/gui-usage" } }],
        },
        {
          label: "CLI Usages",
          collapsed: true,
          items: [{ autogenerate: { directory: "docs/cli-usage" } }],
        },
        {
          label: "AI Agent Usage",
          collapsed: true,
          items: [{ autogenerate: { directory: "docs/agent-usage" } }],
        },
        {
          label: "Python Usages",
          collapsed: true,
          items: [{ autogenerate: { directory: "docs/api-usage/python" } }],
        },
        {
          label: "API Usages",
          collapsed: true,
          items: [
            "docs/api-usage",
            "docs/api-usage/rust-api",
            "docs/api-usage/r-api",
          ],
        },
        {
          label: "Advanced Guides",
          collapsed: true,
          items: [{ autogenerate: { directory: "docs/advance-guides" } }],
        },
        {
          label: "Tutorials",
          collapsed: true,
          items: [
            "docs/tutorials/intro",
            {
              label: "On a phone",
              items: ["docs/tutorials/tutorial-1", "docs/tutorials/tutorial-2"],
            },
            {
              label: "Command line",
              items: ["docs/tutorials/tutorial-3", "docs/tutorials/tutorial-4"],
            },
            {
              label: "Python",
              items: ["docs/tutorials/tutorial-5", "docs/tutorials/tutorial-6"],
            },
            {
              label: "AI agent",
              items: ["docs/tutorials/tutorial-7"],
            },
          ],
        },
        { label: "Releases", slug: "docs/releases" },
        { label: "Support", slug: "docs/support" },
        { label: "Terms and Conditions", slug: "docs/terms" },
        { label: "Privacy Policy", slug: "docs/privacy" },
      ],
    }),
    markdoc(),
  ],
  vite: {
    plugins: [tailwindcss()],
  },
});
