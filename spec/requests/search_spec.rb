# frozen_string_literal: true

require "rails_helper"

describe "SearchController" do
  let!(:project) { create(:project) }
  let(:search_criteria) { project.name }
  let(:user) { create :user }

  describe "GET /search", type: :request do
    it "requires a log in to search" do
      visit search_path(params: { q: search_criteria })
      expect(page).to have_content "Login to Libraries.io"
    end

    context "when logged in" do
      before do
        login(user)
      end

      context "without search criteria" do
        let(:search_criteria) { "" }

        it "renders instructions to try again" do
          visit search_path(params: { q: search_criteria })

          expect(page).not_to have_content project.name
          expect(page).to have_content "Please provide search criteria and try again"
        end
      end

      it "renders results" do
        visit search_path(params: { q: search_criteria })
        expect(page).to have_content project.name
      end

      it "renders results when only filters are given" do
        visit search_path(params: { platforms: project.platform, sort: "rank", order: "desc" })
        expect(page).to have_content project.name
      end

      it "does not render projects that don't match the filters" do
        visit search_path(params: { platforms: "Go" })
        expect(page).not_to have_content project.name
      end
    end
  end

  describe "GET /search.atom", type: :request do
    it "requires a log in to search" do
      visit search_path(params: { q: search_criteria }, format: :atom)
      expect(page).to have_content "Login to Libraries.io"
    end

    context "when logged in" do
      before do
        login(user)
      end

      context "without search criteria" do
        let(:search_criteria) { "" }

        it "renders no results" do
          visit search_path(params: { q: search_criteria }, format: :atom)

          expect(page).not_to have_content project.name
        end
      end

      it "renders an atom feed of results" do
        visit search_path(params: { q: search_criteria }, format: :atom)
        expect(page).to have_content project.name
      end
    end
  end
end
