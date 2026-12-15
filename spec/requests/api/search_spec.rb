# frozen_string_literal: true

require "rails_helper"

describe "API::SearchController" do
  describe "GET /api/search", type: :request do
    let!(:user) { create(:user) }
    let!(:project) { create :project, name: "charisma-generator" }
    let!(:other_project) { create :project, name: "wisdom-generator" }
    let!(:version) { create(:version, project: project, number: "1.0.0") }

    context "with missing api key" do
      it "returns unauthorized" do
        get "/api/search"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context "with an invalid api key" do
      it "returns forbidden" do
        get "/api/search?api_key=abc123"

        expect(response).to have_http_status(:forbidden)
      end
    end

    context "with valid api key" do
      it "renders successfully" do
        get "/api/search", params: { api_key: user.api_key, q: "charisma" }

        expect(response).to have_http_status(:success)
        expect(response.content_type).to start_with("application/json")
        response_hash = JSON.parse(response.body)
        expect(response_hash.size).to eq(1)
        expect(response_hash.first.keys).to include("versions")
      end

      it "renders successfully with include_versions=false" do
        get "/api/search", params: { api_key: user.api_key, q: "charisma", include_versions: false }

        expect(response.content_type).to start_with("application/json")
        response_hash = JSON.parse(response.body)
        expect(response_hash.size).to eq(1)
        expect(response_hash.first.keys).not_to include("versions")
      end

      it "renders the full project json" do
        get "/api/search", params: { api_key: user.api_key, q: "charisma" }

        response_hash = JSON.parse(response.body)
        expect(response_hash.size).to eq(1)
        expect(response_hash.first).to include(
          "name" => "charisma-generator",
          "platform" => "Rubygems",
          "latest_release_number" => "1.0.0",
          "versions" => [include("number" => "1.0.0")]
        )
      end

      it "honors per_page" do
        get "/api/search", params: { api_key: user.api_key, q: "generator", per_page: 1 }

        expect(JSON.parse(response.body).size).to eq(1)
      end

      it "returns projects for filters without a query" do
        get "/api/search", params: { api_key: user.api_key, platforms: project.platform, sort: "rank" }

        expect(JSON.parse(response.body).pluck("name")).to match_array(%w[charisma-generator wisdom-generator])
      end

      it "returns no projects for a query that matches nothing" do
        get "/api/search", params: { api_key: user.api_key, q: "fhqwhgads" }

        expect(JSON.parse(response.body)).to be_empty
      end
    end
  end
end
