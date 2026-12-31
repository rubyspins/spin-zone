# strict: true

module SpinZone
  class Error < StandardError; end
  class InvalidZoneName < Error; end
  class UnknownZone < Error; end
  class MissingTzdata < Error; end
  class InvalidTzfile < Error; end
  class AmbiguousTime < Error; end
  class NonexistentTime < Error; end
end
