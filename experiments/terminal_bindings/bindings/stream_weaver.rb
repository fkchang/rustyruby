# StreamWeaver static and interactive declarations share one dispatcher.
use_plugin './_stream_weaver_shared.rb'

# A panel uses ratcn unless the app selects another panel plugin.
use_plugin './ratcn.rb'
require_relative '_panel'
StreamWeaverPanel.install(self, 'ratcn::Panel')
