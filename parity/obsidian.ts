// Stands in for the `obsidian` module, which only exists inside Obsidian: the few names the plugin's core imports as values.
import moment from "moment";

export { moment };
export class Notice {
    constructor(message?: string) {
        console.warn(message);
    }
}
export class Component {}
export class Modal {}
export class FuzzySuggestModal {}
export class ItemView {}
export class Plugin {}
export class PluginSettingTab {}
export class Setting {}
export class TFile {}
export class TFolder {}
export class MarkdownRenderer {}
export class MarkdownRenderChild {}
export const Platform = { isMobile: true, isDesktop: false, isPhone: true };
export const getAllTags = () => [];
export const setIcon = () => undefined;
export const normalizePath = (path: string) => path;
export const getLanguage = () => "en";
export const requestUrl = () => Promise.reject(new Error("No network"));
