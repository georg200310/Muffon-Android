import { installMobileMainProcess } from './mainProcess'

// Must run before the application imports helpers that access window.mainProcess.
installMobileMainProcess()
