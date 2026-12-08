import {mount} from 'svelte'
import './extensions/ArrayExtensions'
import '@fontsource/roboto/300.css'
import '@fontsource/roboto/400.css'
import '@fontsource/roboto/700.css'
import './tedi-tokens.css'
import './global.css'
import App from './App.svelte'
import {initErrorHandlers} from 'src/api/errorHandlers'

initErrorHandlers()

mount(App, {target: document.getElementById('app')!})
