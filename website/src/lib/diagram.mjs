import mermaid from '@mermaid-js/mermaid-base'
import { flowchart } from '@mermaid-js/diagram-flowchart'

await mermaid.registerPlugins([flowchart])
mermaid.initialize({
  startOnLoad: false,
  securityLevel: 'stricter',
  theme: 'base',
  themeVariables: {
    fontFamily: '"Geist Variable", sans-serif',
    fontSize: '16px',
    primaryColor: '#ffffff',
    primaryTextColor: '#101010',
    primaryBorderColor: '#dedede',
    lineColor: '#006b53',
  },
  flowchart: { curve: 'basis', padding: 12, nodeSpacing: 24, rankSpacing: 40, wrappingWidth: 148 },
})

// GitHub and the site share the same plain flowchart. Keep configuration here.
export async function diagram(source, index) {
  if (!/^flowchart\s/.test(source) || source.length > 16000 || source.includes('%%{'))
    throw Error('Expected a plain roadmap flowchart')
  const { svg } = await mermaid.render('roadmap-flow-' + index, source)
  return { source, svg }
}
