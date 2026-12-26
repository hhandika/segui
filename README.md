# SEGUI <img src="https://raw.githubusercontent.com/hhandika/segui/main/assets/launcher/iconDesktop.png" alt="segul logo" align="right" width="150"/>

![Segui-Tests](https://github.com/hhandika/segui/workflows/test/badge.svg)

<!-- ![GH-Downloads](https://img.shields.io/github/downloads/hhandika/segui/total?color=blue&label=gh-release-downloads) -->

![last-commit](https://img.shields.io/github/last-commit/hhandika/segui)
![License](https://img.shields.io/github/license/hhandika/segui)

A GUI version of [segul](https://github.com/hhandika/segul), an ultrafast, memory-efficient application for genomic data exploration and shaping. It performs similarly to the CLI version of the app with the convenience of GUI while still retaining reproducibility through logging support. The GUI version support iOS, iPadOS and Android, and macOS, Windows, and Linux.

## Installation

### Desktop

[<img style="padding-left: 15" alt="Microsoft Store download" src="https://get.microsoft.com/images/en-us%20dark.svg" width="200" />](https://apps.microsoft.com/detail/SEGUI/9NP1BQ6FW9PW?mode=direct)

[<img
    style="padding: 15"
    src="https://tools.applemediaservices.com/api/badges/download-on-the-mac-app-store/black/en-us?size=250x83&amp;releaseDate=1716076800"
    alt="Download on the Mac App Store"
    width="220"
  />](https://apps.apple.com/us/app/segui/id6447999874?mt=12&itsct=apps_box_badge&itscg=30200)

[![Get it from the Snap Store](https://snapcraft.io/static/images/badges/en/snap-store-black.svg)](https://snapcraft.io/segui)

### Mobile

[<img style="padding-left: 15" src="https://tools.applemediaservices.com/api/badges/download-on-the-app-store/black/en-us?size=250x83&amp;releaseDate=1716076800" alt="Download on the App Store" width="180">](https://apps.apple.com/us/app/segui/id6447999874?itsct=apps_box_badge&itscg=30200)

[<img
    alt="Get it on Google Play"
    src="https://play.google.com/intl/en_us/badges/static/images/badges/en_badge_web_generic.png"
    height="80"
  />](https://play.google.com/store/apps/details?id=com.hhandika.segui&pcampaignid=pcampaignidMKT-Other-global-all-co-prtnr-py-PartBadge-Mar2515-1)

Learn more about device requirements and GUI app installation in the [documentation](https://segul.app/docs/installation/install_gui/).

## What's New in SEGUI 1.2.0

SEGUI 1.2.0 brings new tools available in SEGUL v0.25.0 and a redesigned GUI with improved usability and performance.

New tools:

- **Alignment distance**: pairwise genetic distances for each alignment, with optional averages within and between populations or species.
- **Alignment trimming**: remove sites by the proportion of missing data or by parsimony informative sites.
- **Alignment unaligning**: remove gaps to produce unaligned sequence files.
- **MAF conversion and summary**: convert whole-genome Multiple Alignment Format (MAF) blocks to FASTA, NEXUS, or PHYLIP alignments, and summarize MAF files before converting them.
- **Sequence addition**: add sequences from many source files to matching destination files.
- **Sequence filtering**: remove individual sequences by length or proportion of gaps (previously CLI only).
- **Sequence transposition**: turn locus alignments into per-sample sequence files.

App improvements:

- An alignment viewer that handles large alignments (tested with 5.4M sites), plus a file inspector.
- A workbench that suggests the next tool to run on a task's output.
- Multi-file input with a directory tree view.
- Output export as ZIP or `.tar.gz` archives.
- A redesigned home screen, tool layout, and icons, with better support for phones and tablets.

## Quick Links

[Feature guides](https://segul.app/docs/features/) · [Alignments](https://segul.app/docs/features/alignments/) · [Genomics](https://segul.app/docs/features/genomics/) · [Sequences](https://segul.app/docs/features/sequences/) · [Trees](https://segul.app/docs/features/trees/)

[File viewers](https://segul.app/docs/features/viewers/) · [Alignment](https://segul.app/docs/features/viewers/alignment/) · [MAF](https://segul.app/docs/features/viewers/maf/) · [Trees and tanglegrams](https://segul.app/docs/features/viewers/tree/) · [Reports](https://segul.app/docs/features/viewers/reports/) · [Tables](https://segul.app/docs/features/viewers/tables/)

| Feature                        | Quick Link                                                                                                                        |
| ------------------------------ | --------------------------------------------------------------------------------------------------------------------------------- |
| [Alignment concatenation](https://segul.app/docs/features/alignments/#alignment-concatenation) | [CLI](https://segul.app/docs/cli-usage/align-concat/) / [GUI](https://segul.app/docs/gui-usage/align-concat/)             |
| [Alignment conversion](https://segul.app/docs/features/alignments/#alignment-conversion) | [CLI](https://segul.app/docs/cli-usage/align-convert/) / [GUI](https://segul.app/docs/gui-usage/align-convert/)           |
| [Alignment distance](https://segul.app/docs/features/alignments/#alignment-distance) | [CLI](https://segul.app/docs/cli-usage/align-distance/) / [GUI](https://segul.app/docs/gui-usage/align-distance/)         |
| [Alignment filtering](https://segul.app/docs/features/alignments/#alignment-filtering) | [CLI](https://segul.app/docs/cli-usage/align-filter/) / [GUI](https://segul.app/docs/gui-usage/align-filter/)             |
| [Alignment splitting](https://segul.app/docs/features/alignments/#alignment-splitting) | [CLI](https://segul.app/docs/cli-usage/align-split/) / [GUI](https://segul.app/docs/gui-usage/align-split/)               |
| [Alignment partition conversion](https://segul.app/docs/features/alignments/#alignment-partition-conversion) | [CLI](https://segul.app/docs/cli-usage/align-partition/) / [GUI](https://segul.app/docs/gui-usage/align-partition/)       |
| [Alignment summary statistics](https://segul.app/docs/features/alignments/#alignment-summary) | [CLI](https://segul.app/docs/cli-usage/align-summary/) / [GUI](https://segul.app/docs/gui-usage/align-summary/)           |
| [Alignment trimming](https://segul.app/docs/features/alignments/#alignment-trimming) | [CLI](https://segul.app/docs/cli-usage/align-trim/) / [GUI](https://segul.app/docs/gui-usage/align-trim/)                 |
| [Alignment unaligning](https://segul.app/docs/features/alignments/#alignment-unalignment) | [CLI](https://segul.app/docs/cli-usage/align-unalign/) / [GUI](https://segul.app/docs/gui-usage/align-unalign/)           |
| [Genomic read summary](https://segul.app/docs/features/genomics/#read-summary) | [CLI](https://segul.app/docs/cli-usage/read-summary/) / [GUI](https://segul.app/docs/gui-usage/read-summary/)             |
| [Genomic contig summary](https://segul.app/docs/features/genomics/#contig-summary) | [CLI](https://segul.app/docs/cli-usage/contig-summary/) / [GUI](https://segul.app/docs/gui-usage/contig-summary/)         |
| [MAF conversion](https://segul.app/docs/features/genomics/#maf-conversion) | [CLI](https://segul.app/docs/cli-usage/maf-convert/) / [GUI](https://segul.app/docs/gui-usage/maf-convert/)               |
| [MAF summary statistics](https://segul.app/docs/features/genomics/#maf-summary) | [CLI](https://segul.app/docs/cli-usage/maf-summary/) / [GUI](https://segul.app/docs/gui-usage/maf-summary/)               |
| [Sequence addition](https://segul.app/docs/features/sequences/#sequence-addition) | [CLI](https://segul.app/docs/cli-usage/sequence-add/) / [GUI](https://segul.app/docs/gui-usage/sequence-add/)             |
| [Sequence extraction](https://segul.app/docs/features/sequences/#sequence-extraction) | [CLI](https://segul.app/docs/cli-usage/sequence-extract/) / [GUI](https://segul.app/docs/gui-usage/sequence-extract/)     |
| [Sequence filtering](https://segul.app/docs/features/sequences/#sequence-filtering) | [CLI](https://segul.app/docs/cli-usage/sequence-filter/) / [GUI](https://segul.app/docs/gui-usage/sequence-filter/)       |
| [Sequence ID extraction](https://segul.app/docs/features/sequences/#sequence-id-extraction) | [CLI](https://segul.app/docs/cli-usage/sequence-id/) / [GUI](https://segul.app/docs/gui-usage/sequence-id/)               |
| [Sequence ID mapping](https://segul.app/docs/features/sequences/#sequence-id-mapping) | [CLI](https://segul.app/docs/cli-usage/sequence-map/) / [GUI](https://segul.app/docs/gui-usage/sequence-id-map/)          |
| [Sequence ID renaming](https://segul.app/docs/features/sequences/#sequence-id-renaming) | [CLI](https://segul.app/docs/cli-usage/sequence-rename/) / [GUI](https://segul.app/docs/gui-usage/sequence-rename/)       |
| [Sequence removal](https://segul.app/docs/features/sequences/#sequence-removal) | [CLI](https://segul.app/docs/cli-usage/sequence-remove/) / [GUI](https://segul.app/docs/gui-usage/sequence-remove/)       |
| [Sequence translation](https://segul.app/docs/features/sequences/#sequence-translation) | [CLI](https://segul.app/docs/cli-usage/sequence-translate/) / [GUI](https://segul.app/docs/gui-usage/sequence-translate/) |
| [Sequence transposition](https://segul.app/docs/features/sequences/#sequence-transposition) | [CLI](https://segul.app/docs/cli-usage/sequence-transpose/) / [GUI](https://segul.app/docs/gui-usage/sequence-transpose/) |
