.DEFAULT_GOAL := make

MODULE_CACHE_DIR ?= $(CURDIR)/.cache/clang/ModuleCache
SWIFT_SANDBOX_FLAG ?= --disable-sandbox

ACTIONS := build test run test-xcode doclint
TARGETS := Numen NumenCore NumenNetwork NumenRealityKit NumenRuntime NumenSimulation NumenServer NumenServerHarness
PLATFORMS := mac pad phone tv vision linux

ACTION ?= build
TARGET ?= Numen
PLATFORM ?= mac
VERSION ?=
PLAN ?= Numen
SCHEME ?= Numen

ifeq ($(TARGET),NumebRuntime)
TARGET := NumenRuntime
endif

.PHONY: make
make:
	@bash -c '\
set -euo pipefail; \
module_cache_dir="$(MODULE_CACHE_DIR)"; \
mkdir -p "$$module_cache_dir"; \
export CLANG_MODULE_CACHE_PATH="$$module_cache_dir"; \
ACTION="$(ACTION)"; TARGET="$(TARGET)"; PLATFORM="$(PLATFORM)"; VERSION="$(VERSION)"; PLAN="$(PLAN)"; SCHEME="$(SCHEME)"; \
valid_item() { \
  local value="$$1"; shift; \
  for opt in $$@; do \
    if [ "$$opt" = "$$value" ]; then \
      return 0; \
    fi; \
  done; \
  return 1; \
}; \
if ! valid_item "$$ACTION" $(ACTIONS); then \
  echo "✗ Unsupported ACTION=$$ACTION (expected one of: $(ACTIONS))" >&2; \
  exit 2; \
fi; \
if ! valid_item "$$TARGET" $(TARGETS); then \
  echo "✗ Unsupported TARGET=$$TARGET (expected one of: $(TARGETS))" >&2; \
  exit 3; \
fi; \
if ! valid_item "$$PLATFORM" $(PLATFORMS); then \
  echo "✗ Unsupported PLATFORM=$$PLATFORM (expected one of: $(PLATFORMS))" >&2; \
  exit 4; \
fi; \
dispatch_swift () { \
  local action="$$1"; shift; \
  local target="$$1"; shift; \
  local cmd=""; \
  case "$$action" in \
    build) cmd="swift build $(SWIFT_SANDBOX_FLAG) --target \"$$target\"";; \
    test) \
      if [ "$$target" = "Numen" ]; then \
        cmd="swift test $(SWIFT_SANDBOX_FLAG)"; \
      else \
        cmd="swift test $(SWIFT_SANDBOX_FLAG) --filter \"$$target\""; \
      fi;; \
    doclint) cmd="./Scripts/lint-docs.sh";; \
    run) cmd="swift run $(SWIFT_SANDBOX_FLAG) --target \"$$target\"";; \
  esac; \
  echo "▶ $$cmd"; \
  eval "$$cmd"; \
}; \
run_test_plan () { \
  local raw_plan="$$1"; shift; \
  local scheme="$$1"; shift; \
  local plan_file="$$raw_plan"; \
  local plan_name="$$raw_plan"; \
  local has_xcode_project=0; \
  if compgen -G "*.xcodeproj" >/dev/null 2>&1 || compgen -G "*.xcworkspace" >/dev/null 2>&1; then \
    has_xcode_project=1; \
  fi; \
  if [ "$$has_xcode_project" -eq 0 ]; then \
    echo "ℹ️ No Xcode project/workspace found; falling back to swift test."; \
    dispatch_swift test "Numen"; \
    return 0; \
  fi; \
  case "$$raw_plan" in \
    *.xctestplan) \
      plan_name="$${raw_plan%.xctestplan}";; \
    *) \
      plan_file="$$raw_plan.xctestplan";; \
  esac; \
  plan_name="$${plan_name##*/}"; \
  if [ ! -f "$$plan_file" ]; then \
    echo "✗ Test plan '$$plan_file' not found" >&2; \
    exit 6; \
  fi; \
  local destination="platform=macOS"; \
  local cmd="xcodebuild -scheme \"$$scheme\" -destination \"$$destination\" -configuration Debug -skipPackagePluginValidation -testPlan \"$$plan_name\" test"; \
  echo "▶ $$cmd"; \
  eval "$$cmd"; \
}; \
dispatch_xcode () { \
  local action="$$1"; shift; \
  local target="$$1"; shift; \
  local platform="$$1"; shift; \
  local version="$$1"; shift; \
  local plan="$$1"; shift; \
  local dest_platform=""; \
  local device=""; \
  local default_version=""; \
  case "$$platform" in \
    pad) dest_platform="iOS Simulator"; device="iPad Pro 11-inch (M5)"; default_version="26.1";; \
    phone) dest_platform="iOS Simulator"; device="iPhone 17 Pro"; default_version="26.1";; \
    tv) dest_platform="tvOS Simulator"; device="Apple TV 4K (3rd generation)"; default_version="18.0";; \
    vision) dest_platform="visionOS Simulator"; device="Apple Vision Pro"; default_version="2.0";; \
    *) echo "✗ Platform $$platform is not routed through xcodebuild" >&2; exit 5;; \
  esac; \
  if [ -z "$$version" ]; then \
    version="$$default_version"; \
  fi; \
  local destination="platform=$$dest_platform,name=$$device"; \
  if [ -n "$$version" ]; then \
    destination="$$destination,OS=$$version"; \
  fi; \
  local extra_plan=""; \
  if [ "$$action" = "test" ] && [ -n "$$plan" ]; then \
    local plan_file="$$plan"; \
    local plan_name="$$plan"; \
    case "$$plan" in \
      *.xctestplan) \
        plan_name="$${plan%.xctestplan}";; \
      *) \
        plan_file="$$plan.xctestplan";; \
    esac; \
    plan_name="$${plan_name##*/}"; \
    if [ ! -f "$$plan_file" ]; then \
      echo "✗ Test plan '$$plan_file' not found" >&2; \
      exit 7; \
    fi; \
    extra_plan="-testPlan \"$$plan_name\""; \
  fi; \
  local base="xcodebuild -scheme \"$$target\" -destination \"$$destination\" -configuration Debug -skipPackagePluginValidation"; \
  local cmd=""; \
  case "$$action" in \
    build) cmd="$$base build";; \
    test) cmd="$$base $$extra_plan test";; \
    run) cmd="$$base build";; \
  esac; \
  echo "▶ $$cmd"; \
  eval "$$cmd"; \
  if [ "$$action" = "run" ]; then \
    echo "ℹ️ Build completed. Launch the product in the $${dest_platform} manually until an executable target is available."; \
  fi; \
}; \
case "$$PLATFORM" in \
  mac) \
    if [ "$$ACTION" = "test-xcode" ]; then \
      workspace=".swiftpm/xcode/package.xcworkspace"; \
      scheme="$(SCHEME)"; \
      if [ -z "$$scheme" ]; then scheme="Numen"; fi; \
      plan_opt=""; \
      if [ -n "$$PLAN" ]; then \
        plan_name="$$PLAN"; \
        case "$$PLAN" in \
          *.xctestplan) plan_name="$${PLAN%.xctestplan}";; \
        esac; \
        plan_opt="-testPlan \"$$plan_name\""; \
      fi; \
      if [ -d "$$workspace" ]; then \
        cmd="xcodebuild -workspace \"$$workspace\" -scheme \"$$scheme\" -destination platform=macOS -skipPackagePluginValidation $$plan_opt test"; \
      else \
        cmd="xcodebuild -scheme \"$$scheme\" -destination platform=macOS -skipPackagePluginValidation -package-path . $$plan_opt test"; \
      fi; \
      echo "▶ $$cmd"; \
      eval "$$cmd"; \
    elif [ "$$ACTION" = "test" ] && [ "$$TARGET" = "Numen" ] && [ -n "$$PLAN" ]; then \
      run_test_plan "$$PLAN" "$$SCHEME"; \
    else \
      dispatch_swift "$$ACTION" "$$TARGET"; \
    fi;; \
  linux) \
    if [ "$(shell uname -s)" = "Darwin" ]; then \
      echo "▶ Running in container (swiftlang/swift:6.2) for Linux target"; \
      ./Scripts/test-linux-container.sh; \
    else \
      dispatch_swift "$$ACTION" "$$TARGET"; \
    fi;; \
  pad|phone|tv|vision) \
    dispatch_xcode "$$ACTION" "$$TARGET" "$$PLATFORM" "$$VERSION" "$$PLAN";; \
esac'
