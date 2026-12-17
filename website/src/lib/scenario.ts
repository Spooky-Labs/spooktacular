export const shellPrompt = 'spookylabs$'

// Sample guests have Swift and an App package in the remote user's home directory.
export const versions = { dev: '27.1', build: '27.0' }
export const testArgs = '-- swift test --package-path App'
export const testCommand = (guest: string) => 'spook exec ' + guest + ' ' + testArgs
export const testOutput = '✔ Test run with 24 tests passed after 1.3 seconds.'
