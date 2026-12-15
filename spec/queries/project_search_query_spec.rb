# frozen_string_literal: true

require "rails_helper"

RSpec.describe ProjectSearchQuery do
  subject(:search) { described_class.new(term) }

  let!(:falco) { create(:project, platform: "Cargo", language: "Rust", name: "falco", description: "bird brain") }
  let!(:slippy) { create(:project, platform: "Go", language: "Go", name: "slippy", licenses: "WTFPL") }
  let!(:slimy) { create(:project, platform: "Rubygems", language: "Ruby", name: "slimy", keywords_array: %w[laser beam]) }

  describe "#results" do
    context "with unmatching term" do
      let(:term) { "fhqwhgads" }

      it "finds by name" do
        expect(search.results).to be_empty
      end
    end

    context "with term exact match name" do
      let(:term) { "slimy" }

      it "finds near matches" do
        expect(search.results).to contain_exactly(slimy, slippy)
      end
    end

    context "with term prefix match name" do
      let(:term) { "sli" }

      it "finds near matches" do
        expect(search.results).to contain_exactly(slimy, slippy)
      end
    end

    context "with term exact match description" do
      let(:term) { "brain" }

      xit "finds by description" do
        expect(search.results).to contain_exactly(falco)
      end
    end

    describe "filtering" do
      let(:term) { "sli" }

      context "by platform" do
        subject(:search) { described_class.new(term, platforms: ["Go"]) }

        it "limits results to any given platform" do
          expect(search.results).to contain_exactly(slippy)
        end
      end

      context "by language" do
        subject(:search) { described_class.new(term, languages: %w[Ruby Rust]) }

        it "filters out projects not of any of the given langauges" do
          expect(search.results).to contain_exactly(slimy)
        end
      end

      context "by licenses" do
        subject(:search) { described_class.new(term, licenses: ["WTFPL"]) }

        it "filters out projects without given license" do
          expect(search.results).to contain_exactly(slippy)
        end
      end

      context "by keyword" do
        subject(:search) { described_class.new(term, keywords: ["laser"]) }

        it "filters out projects without given keyword" do
          expect(search.results).to contain_exactly(slimy)
        end
      end
    end

    context "without a term" do
      let(:term) { nil }

      before do
        falco.update_columns(rank: 5)
        slippy.update_columns(rank: 10)
        slimy.update_columns(rank: nil)
      end

      it "returns every project, highest rank first and unranked last" do
        expect(search.results.to_a).to eq([slippy, falco, slimy])
      end

      it "applies filters" do
        expect(described_class.new("", platforms: %w[Go Cargo]).results.to_a).to eq([slippy, falco])
      end

      it "sorts by rank with unranked projects last" do
        expect(described_class.new("", sort: "rank").results.to_a).to eq([slippy, falco, slimy])
      end

      it "does not return removed projects" do
        falco.update_columns(status: "Removed")

        expect(search.results).to contain_exactly(slippy, slimy)
      end
    end
  end
end
