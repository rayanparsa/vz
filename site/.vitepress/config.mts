// The site is built from the repository's own Markdown: docs/ and examples/.
import fs from 'node:fs'
import path from 'node:path'
import { defineConfig } from 'vitepress'
import { withMermaid } from 'vitepress-plugin-mermaid'

const root = path.resolve(__dirname, '../..')
const repo = 'https://github.com/rayanparsa/vz'

function title(file: string): string {
  const heading = fs.readFileSync(file, 'utf8').match(/^# (.+)$/m)
  return heading ? heading[1].replace(/`/g, '') : path.basename(file, '.md')
}

function section(dir: string, text: string) {
  const items = fs
    .readdirSync(path.join(root, 'docs', dir))
    .filter((f) => f.endsWith('.md'))
    .sort()
    .map((f) => ({ text: title(path.join(root, 'docs', dir, f)), link: `/docs/${dir}/${f.replace(/\.md$/, '')}` }))
  return { text, collapsed: false, items }
}

const examples = fs
  .readdirSync(path.join(root, 'examples'))
  .filter((d) => fs.existsSync(path.join(root, 'examples', d, 'README.md')))
  .sort()
  .map((d) => ({ text: title(path.join(root, 'examples', d, 'README.md')), link: `/examples/${d}/` }))

// Links to files the site does not render (lab.yaml, init/, sources) go to GitHub.
function githubLinks(md: any) {
  const render = md.renderer.rules.link_open ?? ((t: any, i: number, o: any, e: any, s: any) => s.renderToken(t, i, o))
  md.renderer.rules.link_open = (tokens: any, idx: number, options: any, env: any, self: any) => {
    const href: string = tokens[idx].attrGet('href') ?? ''
    if (href && !/^([a-z]+:|#|\/)/.test(href) && env.realPath) {
      const [target] = href.split('#')
      const abs = path.resolve(path.dirname(env.realPath), target)
      const rel = path.relative(root, abs)
      const onSite = /^(docs|examples)\//.test(rel)
      const page = onSite && (/\.md$/.test(target) || fs.existsSync(path.join(abs, 'README.md')))
      const image = /\.(svg|png|jpe?g|gif)$/.test(target)
      if (!page && !image && !rel.startsWith('..')) {
        const kind = fs.existsSync(abs) && fs.statSync(abs).isDirectory() ? 'tree' : 'blob'
        tokens[idx].attrSet('href', `${repo}/${kind}/main/${rel}`)
      }
    }
    return render(tokens, idx, options, env, self)
  }
}

// Placeholders like <node> or disk<N> are text on GitHub but would be Vue elements here.
const htmlTags = /^<\/?(a|b|br|code|details|div|em|i|img|kbd|p|picture|source|span|strong|sub|summary|sup|table|td|th|tr)\b/i
function placeholders(md: any) {
  md.core.ruler.push('placeholders', (state: any) => {
    const walk = (tokens: any[]) => {
      for (const t of tokens) {
        if ((t.type === 'html_inline' || t.type === 'html_block') && !htmlTags.test(t.content.trim()) && !t.content.trim().startsWith('<!--')) {
          t.type = 'text'
        }
        if (t.children) walk(t.children)
      }
    }
    walk(state.tokens)
  })
}

export default withMermaid(
  defineConfig({
    title: 'vz',
    description: 'Declarative VM and network labs on macOS',
    base: '/vz/',
    srcDir: '..',
    srcExclude: ['README.md', 'AGENTS.md', 'CODE_OF_CONDUCT.md', 'SECURITY.md', '.github/**', 'Sources/**', 'Tests/**', '**/node_modules/**'],
    rewrites: {
      'site/index.md': 'index.md',
      'docs/README.md': 'docs/index.md',
      'examples/README.md': 'examples/index.md',
      'examples/:name/README.md': 'examples/:name/index.md',
    },
    // The Markdown lives outside site/, where Node cannot find site/node_modules.
    vite: {
      resolve: {
        alias: [{ find: /^vue($|\/.*)/, replacement: path.resolve(__dirname, '../node_modules/vue') + '$1' }],
      },
    },
    // Page views, counted by GoatCounter: no cookies, no personal data.
    head: [
      [
        'script',
        {
          async: '',
          src: 'https://gc.zgo.at/count.v4.js',
          integrity: 'sha384-nRw6qfbWyJha9LhsOtSb2YJDyZdKvvCFh0fJYlkquSFjUxp9FVNugbfy8q1jdxI+',
          crossorigin: 'anonymous',
          'data-goatcounter': 'https://rayanparsa-vz.goatcounter.com/count',
        },
      ],
    ],
    cleanUrls: true,
    lastUpdated: true,
    markdown: {
      config: (md) => {
        githubLinks(md)
        placeholders(md)
      },
    },
    themeConfig: {
      nav: [
        { text: 'Quick start', link: '/docs/getting-started/quick-start' },
        { text: 'Docs', link: '/docs/' },
        { text: 'Examples', link: '/examples/' },
        { text: 'v1.0.0', link: `${repo}/releases/latest` },
      ],
      sidebar: {
        '/docs/': [
          section('getting-started', 'Getting started'),
          section('guides', 'Guides'),
          section('reference', 'Reference'),
          { text: 'Help', items: [{ text: 'FAQ', link: '/docs/faq' }, { text: 'Troubleshooting', link: '/docs/troubleshooting' }] },
          section('architecture', 'Architecture'),
          section('development', 'Development'),
        ],
        '/examples/': [{ text: 'Examples', link: '/examples/', items: examples }],
      },
      socialLinks: [{ icon: 'github', link: repo }],
      editLink: { pattern: `${repo}/edit/main/:path` },
      search: { provider: 'local' },
      outline: [2, 3],
    },
  }),
)
