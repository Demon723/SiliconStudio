# SiliconStudio — R&D build & verification targets
APP      = SiliconStudio
SCHEME   = SiliconStudio
CONFIG   = Debug
SRC_DIR  = SiliconStudio
BIN      = .build/silogictests

# Foundation-level sources compiled into the headless logic-test harness.
# (SwiftUI/SceneKit views are excluded — they need the app target.)
TEST_SOURCES = \
	$(SRC_DIR)/Models.swift \
	$(SRC_DIR)/SilliBrain.swift \
	$(SRC_DIR)/DesignRuleEngine.swift \
	$(SRC_DIR)/SignalIntegrity.swift \
	$(SRC_DIR)/MechanicalAnalysis.swift \
	$(SRC_DIR)/RealPartsCatalog.swift \
	$(SRC_DIR)/ComponentLibrary.swift \
	$(SRC_DIR)/ComponentAdvisor.swift \
	$(SRC_DIR)/HardwareDiff.swift \
	$(SRC_DIR)/DesignTimeline.swift \
	$(SRC_DIR)/FirmwareGenerator.swift \
	$(SRC_DIR)/GazeCommands.swift \
	$(SRC_DIR)/ManufacturingExporter.swift \
	$(SRC_DIR)/WebShareExporter.swift \
	$(SRC_DIR)/AIHardwareOrchestrator.swift \
	$(SRC_DIR)/HardwareAgent.swift \
	$(SRC_DIR)/LODTiers.swift \
	$(SRC_DIR)/PinDatabase.swift \
	$(SRC_DIR)/ElectricalValidator.swift \
	$(SRC_DIR)/ElectricalRepair.swift \
	$(SRC_DIR)/DesignVerification.swift \
	$(SRC_DIR)/FreeroutingBridge.swift \
	$(SRC_DIR)/JLCPartsClient.swift \
	$(SRC_DIR)/NgspiceRunner.swift \
	$(SRC_DIR)/FeatureAugmenter.swift \
	$(SRC_DIR)/KiCadDrcRunner.swift \
	$(SRC_DIR)/MLXBackend.swift \
	$(SRC_DIR)/SilliTrainingData.swift

.PHONY: all build test clean run

all: build test

build:
	xcodebuild -project $(APP).xcodeproj -scheme $(SCHEME) -configuration $(CONFIG) build

$(BIN): Tests/LogicTests/main.swift $(TEST_SOURCES) $(SRC_DIR)/Core/SimulationEngine.cpp $(SRC_DIR)/Core/SimulationEngineC.h
	@mkdir -p .build
	swiftc -O -import-objc-header $(SRC_DIR)/Core/SimulationEngineC.h \
		-o $(BIN) Tests/LogicTests/main.swift $(TEST_SOURCES) \
		$(SRC_DIR)/Core/SimulationEngine.cpp -lc++

test: $(BIN)
	./$(BIN)

# Export prompt→spec JSONL training pairs for MLX fine-tuning.
# Usage: make training-data [OUT=silli-training.jsonl] [LIMIT=N]
TRAIN_BIN = .build/sillitrain
OUT       ?= silli-training.jsonl
LIMIT     ?= 0

$(TRAIN_BIN): Tools/main.swift $(TEST_SOURCES) $(SRC_DIR)/Core/SimulationEngine.cpp $(SRC_DIR)/Core/SimulationEngineC.h
	@mkdir -p .build
	swiftc -O -import-objc-header $(SRC_DIR)/Core/SimulationEngineC.h \
		-o $(TRAIN_BIN) Tools/main.swift $(TEST_SOURCES) \
		$(SRC_DIR)/Core/SimulationEngine.cpp -lc++

training-data: $(TRAIN_BIN)
	./$(TRAIN_BIN) "$(if $(filter /%,$(OUT)),$(OUT),$(CURDIR)/$(OUT))" $(LIMIT)

run: build
	open "$(HOME)/Library/Developer/Xcode/DerivedData/$(APP)-ffztkteqkrsgpredrzxzbkjvlbcp/Build/Products/$(CONFIG)/$(APP).app"

clean:
	rm -f $(BIN)
