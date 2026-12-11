require "rustyruby/seaorm"
RustyRuby::SeaORM.register(self, File.expand_path("../schema.json", __dir__))
