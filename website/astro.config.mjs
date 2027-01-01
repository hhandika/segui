// @ts-check
import { defineConfig } from "astro/config";
import starlight from "@astrojs/starlight";
import tailwindcss from "@tailwindcss/vite";
import markdoc from "@astrojs/markdoc";

// https://astro.build/config
export default defineConfig({
  site: "https://segul.app",
  // Keep links to moved guides and the former Docusaurus site working.
  redirects: {
    "/docs/cli-usage/view-tanglegram": "/docs/cli-usage/view-tree/#compare-two-trees",
    "/docs/gui-usage/viewer-tanglegram": "/docs/gui-usage/viewer-tree/#compare-two-trees",
    "/docs/features/viewers/tanglegram": "/docs/features/viewers/tree/#tanglegrams",
    "/docs": "/docs/intro/",
    "/blog": "/",
    "/blog/2023/07/08/updates": "/",
    "/docs/category/installation": "/docs/installation/intro/",
    "/docs/category/gui-usages": "/docs/gui-usage/intro/",
    "/docs/category/cli-usages": "/docs/cli-usage/intro/",
    "/docs/category/api-usages": "/docs/advance-guides/develop/",
    "/docs/api-usage": "/docs/advance-guides/develop/",
    "/docs/api-usage/rust-api": "/docs/advance-guides/develop-rust/",
    "/docs/api-usage/r-api": "/docs/advance-guides/develop-r/",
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
        { label: "What's New", slug: "docs/whats-new" },
        { label: "Quick Start", slug: "docs/quick_start" },
        { label: "CLI vs GUI vs Python", slug: "docs/cli_gui" },
        {
          label: "Features",
          collapsed: true,
          items: [
            { label: "Overview", slug: "docs/features" },
            "docs/features/alignments",
            "docs/features/genomics",
            "docs/features/sequences",
            "docs/features/trees",
            "docs/features/reproducibility",
            {
              label: "File viewers",
              collapsed: true,
              items: [
                { label: "Overview", slug: "docs/features/viewers" },
                "docs/features/viewers/alignment",
                "docs/features/viewers/maf",
                "docs/features/viewers/tree",
                "docs/features/viewers/reports",
                "docs/features/viewers/tables",
              ],
            },
          ],
        },
        {
          label: "Installation",
          collapsed: true,
          items: [{ autogenerate: { directory: "docs/installation" } }],
        },
        {
          label: "GUI Usages",
          collapsed: true,
          items: [
            "docs/gui-usage/intro",
            "docs/gui-usage/databases",
            "docs/gui-usage/align-concat",
            "docs/gui-usage/align-convert",
            "docs/gui-usage/align-distance",
            "docs/gui-usage/align-filter",
            "docs/gui-usage/align-partition",
            "docs/gui-usage/align-split",
            "docs/gui-usage/align-summary",
            "docs/gui-usage/align-trim",
            "docs/gui-usage/align-unalign",
            "docs/gui-usage/read-summary",
            "docs/gui-usage/contig-summary",
            "docs/gui-usage/maf-convert",
            "docs/gui-usage/maf-summary",
            "docs/gui-usage/sequence-add",
            "docs/gui-usage/sequence-id",
            "docs/gui-usage/sequence-id-map",
            "docs/gui-usage/sequence-rename",
            "docs/gui-usage/sequence-extract",
            "docs/gui-usage/sequence-filter",
            "docs/gui-usage/sequence-remove",
            "docs/gui-usage/sequence-translate",
            "docs/gui-usage/sequence-transpose",
            "docs/gui-usage/tree-convert",
            "docs/gui-usage/tree-rename",
            "docs/gui-usage/tree-infer",
            "docs/gui-usage/tree-summary",
            "docs/gui-usage/tree-distance",
            {
              label: "File Viewer",
              collapsed: true,
              items: [
                { label: "Overview", slug: "docs/gui-usage/viewer" },
                { label: "Alignments", slug: "docs/gui-usage/viewer-alignment" },
                { label: "MAF", slug: "docs/gui-usage/viewer-maf" },
                { label: "Trees", slug: "docs/gui-usage/viewer-tree" },
                { label: "Marks and Silhouettes", slug: "docs/gui-usage/viewer-tree-marks" },
                { label: "Summary Reports", slug: "docs/gui-usage/viewer-summary-reports" },
                { label: "Run Reports", slug: "docs/gui-usage/viewer-run-reports" },
                { label: "Tables", slug: "docs/gui-usage/viewer-table" },
                { label: "Figure Composer", slug: "docs/gui-usage/viewer-figures" },
              ],
            },
            "docs/gui-usage/reproducibility",
            "docs/gui-usage/log",
          ],
        },
        {
          label: "CLI Usages",
          collapsed: true,
          items: [
            "docs/cli-usage/intro",
            "docs/cli-usage/command_options",
            "docs/cli-usage/download",
            "docs/cli-usage/align-concat",
            "docs/cli-usage/align-convert",
            "docs/cli-usage/align-distance",
            "docs/cli-usage/align-filter",
            "docs/cli-usage/align-partition",
            "docs/cli-usage/align-split",
            "docs/cli-usage/align-summary",
            "docs/cli-usage/align-trim",
            "docs/cli-usage/align-unalign",
            "docs/cli-usage/maf-convert",
            "docs/cli-usage/maf-summary",
            "docs/cli-usage/read-summary",
            "docs/cli-usage/contig-summary",
            "docs/cli-usage/sequence-add",
            "docs/cli-usage/sequence-extract",
            "docs/cli-usage/sequence-filter",
            "docs/cli-usage/sequence-id",
            "docs/cli-usage/sequence-map",
            "docs/cli-usage/sequence-remove",
            "docs/cli-usage/sequence-rename",
            "docs/cli-usage/sequence-translate",
            "docs/cli-usage/sequence-transpose",
            "docs/cli-usage/tree-convert",
            "docs/cli-usage/tree-infer",
            "docs/cli-usage/tree-summary",
            "docs/cli-usage/tree-distance",
            "docs/cli-usage/tree-rename",
            "docs/cli-usage/tree-collapse",
            {
              label: "File Viewer",
              collapsed: true,
              items: [
                { label: "Overview", slug: "docs/cli-usage/view" },
                { label: "Alignments", slug: "docs/cli-usage/view-align" },
                { label: "MAF", slug: "docs/cli-usage/view-maf" },
                { label: "Trees", slug: "docs/cli-usage/view-tree" },
                { label: "Summary Reports", slug: "docs/cli-usage/view-summary" },
              ],
            },
            "docs/cli-usage/reproducibility",
            "docs/cli-usage/log",
          ],
        },
        {
          label: "Python Usages",
          collapsed: true,
          items: [{ autogenerate: { directory: "docs/api-usage/python" } }],
        },
        {
          label: "AI Agent Usage",
          collapsed: true,
          items: [{ autogenerate: { directory: "docs/agent-usage" } }],
        },
        {
          label: "Advanced Guides",
          collapsed: true,
          items: [
            "docs/advance-guides/architecture",
            "docs/advance-guides/figure-composer",
            "docs/advance-guides/reproducibility",
            "docs/advance-guides/build-gui",
            "docs/advance-guides/build-docs",
            "docs/advance-guides/cross-compilation",
            "docs/advance-guides/debugging",
            {
              label: "Develop with the SEGUL API",
              collapsed: true,
              items: [
                "docs/advance-guides/develop",
                "docs/advance-guides/develop-python",
                "docs/advance-guides/develop-rust",
                "docs/advance-guides/develop-r",
              ],
            },
          ],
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
            {
              label: "Manuscript writing",
              items: ["docs/tutorials/tutorial-8", "docs/tutorials/tutorial-9"],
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
